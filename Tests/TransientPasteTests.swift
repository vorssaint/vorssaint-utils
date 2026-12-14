// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import Carbon.HIToolbox
import CoreGraphics

private let historyBackgroundLane = GeneralPasteboardAccess(label: "VorssaintTests.History")

/// Runs the production paste and restore sequence on a private pasteboard.
/// Held modifiers and key delivery are simulated; no system keys are posted.
enum TransientPasteTests {
    static let pasteboard = NSPasteboard(name: NSPasteboard.Name("VorssaintTransientPasteTests-" + UUID().uuidString))

    struct CGEventSource {
        init?(stateID: CGEventSourceStateID) {}
        static var held: CGEventFlags = []
        static func flagsState(_ state: CGEventSourceStateID) -> CGEventFlags { held }
    }

    final class CGEvent {
        static var inserted: [String] = []
        static var keyUps = 0
        static var destinations: [pid_t] = []
        static var transient = false
        static var formatted = false
        static var rejectCreation = false
        static var onCreation: (() -> Void)?
        static var commands = true
        /// The key of every posted event, down and up.
        static var keys: [CGKeyCode] = []
        var flags: CGEventFlags = []
        let isKeyDown: Bool
        let key: CGKeyCode
        init?(keyboardEventSource: CGEventSource?, virtualKey: CGKeyCode, keyDown: Bool) {
            Self.onCreation?()
            if Self.rejectCreation { return nil }
            isKeyDown = keyDown
            key = virtualKey
        }
        func post(tap: CGEventTapLocation) {
            record(-1)
        }
        func postToPid(_ pid: pid_t) { record(pid) }
        private func record(_ pid: pid_t) {
            Self.destinations.append(pid)
            Self.commands = Self.commands && flags == .maskCommand
            if isKeyDown {
                Self.transient = ClipboardHistorySensitiveText.isTransient((pasteboard.types ?? []).map(\.rawValue))
                Self.formatted = (pasteboard.types ?? []).contains { [.rtf, .html, .png].contains($0) }
            }
            Self.keys.append(key)
            if isKeyDown { Self.inserted.append(pasteboard.string(forType: .string) ?? "") }
            else { Self.keyUps += 1 }
        }
    }

    /// Keep the private AppKit pasteboard on one lane, like production does.
    /// The test lane uses main so the run-loop assertions share its type cache.
    final class GeneralPasteboardAccess {
        static let shared = GeneralPasteboardAccess()
        var completions = 0
        var beforeOwnerRead: (() -> Void)?
        var expireNextRead = false
        var beforeWrite: (() -> Void)?
        var background = false
        var finalCheckFinished = false
        func async<T>(timeout: TimeInterval, _ work: @escaping (_ expired: () -> Bool) -> T?,
                      then completion: @escaping (T?) -> Void) {
            DispatchQueue.main.async {
                if self.expireNextRead {
                    self.expireNextRead = false
                    completion(nil)
                    return
                }
                let value = work { false }
                completion(value)
                self.beforeWrite?()
                self.beforeWrite = nil
            }
        }
        func async(_ work: @escaping () -> Void) { DispatchQueue.main.async(execute: work) }
        func async<T>(_ work: @escaping () -> T, then completion: @escaping (T) -> Void) {
            if background {
                historyBackgroundLane.async(work) { value in
                    completion(value)
                    if value is Bool { self.finalCheckFinished = true }
                }
                return
            }
            DispatchQueue.main.async {
                self.beforeOwnerRead?()
                self.beforeOwnerRead = nil
                let value = work()
                self.completions += 1
                completion(value)
            }
        }
    }

    static var access = "allow"
    #if compiler(>=6.1)
    @available(macOS 15.4, *)
    static var accessBehavior: NSPasteboard.AccessBehavior {
        switch access {
        case "ask": return .ask
        case "deny": return .alwaysDeny
        case "default": return .default
        default: return .alwaysAllow
        }
    }
    #endif

    static var duringWrite: (() -> Void)?
    static var refuseWrite = false
    static func writeTemporaryItem(_ item: NSPasteboardItem) -> Bool {
        let success = !refuseWrite && pasteboard.writeObjects([item])
        duringWrite?()
        return success
    }

    final class PromisedImage: NSObject, NSPasteboardItemDataProvider {
        var reads = 0
        func pasteboard(_ pasteboard: NSPasteboard?, item: NSPasteboardItem,
                        provideDataForType type: NSPasteboard.PasteboardType) {
            reads += 1
            item.setData(Data([1, 2, 3]), forType: type)
        }
    }

    enum ClipboardHistoryService {
        typealias CGEventSource = TransientPasteTests.CGEventSource
        typealias CGEvent = TransientPasteTests.CGEvent
        static let shared = History()
        final class History {
            var ignored: [Int] = []
            func ignoreNextChange(upTo count: Int) { ignored.append(count) }
        }
    }

    /// The data of an installed keyboard layout, read through Text Input
    /// Services. The active input source is never changed.
    private static func layoutData(for identifier: String) -> Data? {
        let filter = [kTISPropertyInputSourceType: kTISTypeKeyboardLayout] as CFDictionary
        let sources = (TISCreateInputSourceList(filter, true)?.takeRetainedValue() as? [TISInputSource]) ?? []
        guard let source = sources.first(where: {
            guard let pointer = TISGetInputSourceProperty($0, kTISPropertyInputSourceID) else { return false }
            return Unmanaged<CFString>.fromOpaque(pointer).takeUnretainedValue() as String == identifier
        }), let pointer = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData)
        else { return nil }
        return Unmanaged<CFData>.fromOpaque(pointer).takeUnretainedValue() as Data
    }

    private static func pump(until condition: () -> Bool) {
        let deadline = Date(timeIntervalSinceNow: 3)
        while !condition(), Date() < deadline {
            RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.005))
        }
    }

    private static func historyPaste(_ suite: TestSuite) {
        let host = TransientPaste.shared
        let original = Data("{\\rtf1 original}".utf8)
        let image = Data([137, 80, 78, 71, 1, 2, 3])
        let text = "Selected 🧪\n\n"
        let markers = ["org.nspasteboard.ConcealedType", "org.nspasteboard.TransientType",
                       "org.nspasteboard.AutoGeneratedType", "com.apple.is-remote-clipboard"]
        let center = NotificationCenter()
        func newRequest() -> ClipboardHistoryPasteRequest {
            ClipboardHistoryPasteRequest(workspace: center, local: center, distributed: center)
        }
        for name in [NSWorkspace.didDeactivateApplicationNotification, NSWorkspace.sessionDidResignActiveNotification,
                     NSWorkspace.willSleepNotification, NSWorkspace.screensDidSleepNotification,
                     NSMenu.didBeginTrackingNotification, NSApplication.willTerminateNotification,
                     NSWindow.didBecomeKeyNotification, Notification.Name("com.apple.screenIsLocked")] {
            let request = newRequest()
            center.post(name: name, object: nil)
            suite.expect(!request.isValid, "a pending history paste ends on \(name)")
        }
        var accessCases: [String] = []
        #if compiler(>=6.1)
        if #available(macOS 15.4, *) { accessCases = ["ask", "deny", "default"] }
        #endif
        let lane = GeneralPasteboardAccess.shared
        let successes = ["paste", "empty board", "after paste copy", "background", "default"]
        for scenario in ["paste", "empty board", "early copy", "later copy", "before write copy",
                         "during write copy", "failure with copy", "after paste copy", "write refused",
                         "reopen", "lose focus", "reuse PID", "alert", "key failure", "last instant",
                         "last instant copy", "background", "quit during write", "modifier returns"] + markers + accessCases {
            access = scenario
            lane.background = scenario == "background"
            lane.finalCheckFinished = false
            let provider = PromisedImage()
            let first = NSPasteboardItem()
            first.setString("previous", forType: .string)
            first.setData(original, forType: .rtf)
            let second = NSPasteboardItem()
            var items = [first, second]
            let marked = markers.contains(scenario)
            if marked {
                second.setDataProvider(provider, forTypes: [.png])
                let marker = NSPasteboardItem()
                marker.setData(Data(), forType: .init(scenario))
                items.append(marker)
            } else {
                second.setData(image, forType: .png)
            }
            pasteboard.clearContents()
            suite.expect(pasteboard.writeObjects(items), "seed the private board for \(scenario)")
            if scenario == "empty board" { pasteboard.clearContents() }
            let count = pasteboard.changeCount
            ClipboardHistoryService.shared.ignored = []
            CGEvent.inserted = []
            CGEvent.destinations = []
            CGEvent.keys = []
            CGEvent.keyUps = 0
            CGEventSource.held = .maskShift
            let pid: pid_t = 902
            let request = newRequest()
            CGEvent.rejectCreation = scenario == "key failure"
            var current = true
            var failed = 0
            func copy() {
                pasteboard.clearContents()
                pasteboard.setString("new copy", forType: .string)
            }
            if scenario == "before write copy" { GeneralPasteboardAccess.shared.beforeWrite = copy }
            refuseWrite = scenario == "write refused" || scenario == "failure with copy"
            duringWrite = {
                if scenario == "during write copy" || scenario == "failure with copy" { copy() }
                if scenario == "alert" { center.post(name: NSWindow.didBecomeKeyNotification, object: nil) }
                if scenario == "quit during write" { center.post(name: NSApplication.willTerminateNotification, object: nil) }
            }
            CGEvent.onCreation = {
                if scenario == "modifier returns" { CGEventSource.held = .maskCommand }
                if scenario == "last instant" { current = false }
                if scenario == "last instant copy" { copy() }
            }
            host.pasteHistoryText(text, targetPID: pid, expectedChangeCount: count, request: request,
                                  isCurrent: { Thread.isMainThread && current }, didFail: { failed += 1 })
            if scenario == "early copy" { copy() }
            RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.04))
            if scenario == "later copy" { copy() }
            if scenario == "lose focus" {
                center.post(name: NSWorkspace.didDeactivateApplicationNotification, object: nil)
            }
            if scenario == "reopen" || scenario == "reuse PID" { current = false }
            CGEventSource.held = []
            pump { failed > 0 || (lane.background ? lane.finalCheckFinished : CGEvent.keyUps > 0) }
            CGEvent.onCreation = nil
            CGEvent.rejectCreation = false
            duringWrite = nil
            refuseWrite = false
            if scenario == "after paste copy" { copy() }
            let posted = successes.contains(scenario)
            if posted {
                suite.expect(failed == 0 && CGEvent.inserted == [text] && CGEvent.commands
                             && CGEvent.destinations == [pid, pid] && CGEvent.keyUps == 1
                             && CGEvent.keys == [GlobalShortcut.pasteKeyCode, GlobalShortcut.pasteKeyCode],
                             "the history action sends both Command-V keys only to the selected app")
                suite.expect(CGEvent.transient && !CGEvent.formatted,
                             "only temporary plain text is offered, excluded from history")
            } else {
                suite.expect(CGEvent.destinations.isEmpty && failed == 1,
                             "no history paste after \(scenario), reported once")
            }
            if scenario == "background" {
                request.cancel()
                host.finishHistoryRestoreBeforeTermination()
                suite.expect(pasteboard.string(forType: .string) == "previous",
                             "quit drains the queued restore without waiting for main-thread delivery")
            } else if posted {
                RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.55))
            }
            RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.02))
            lane.background = false
            if scenario == "ask" || scenario == "deny" {
                suite.expect(pasteboard.changeCount == count, "never request access or replace a denied clipboard")
            }
            if marked {
                suite.expect(provider.reads == 0 && pasteboard.changeCount == count,
                             "a separate \(scenario) protects every promised byte and the owner")
            } else if scenario == "empty board" {
                suite.expect(pasteboard.types?.isEmpty != false, "an empty clipboard stays empty")
            } else if scenario.hasSuffix("copy") {
                suite.expect(!ClipboardHistoryService.shared.ignored.contains(pasteboard.changeCount),
                             "a new copy remains eligible for capture")
                suite.expect(pasteboard.string(forType: .string) == "new copy",
                             "keep the newer clipboard after \(scenario)")
            } else {
                let restored = pasteboard.pasteboardItems ?? []
                suite.expect(restored.count == 2 && restored.first?.string(forType: .string) == "previous"
                             && restored.first?.data(forType: .rtf) == original && restored.last?.data(forType: .png) == image,
                             "preserve all original items after \(scenario)")
            }
        }

        let normal = ClipboardHistoryWrite.text(text).write(to: pasteboard, isExpired: { false })
        suite.expect(normal?.succeeded == true && pasteboard.string(forType: .string) == text
                     && pasteboard.data(forType: .rtf) == nil,
                     "regular single-item Paste instead leaves the unformatted selection on the clipboard")
    }

    static func run(_ suite: TestSuite) {
        defer { pasteboard.releaseGlobally() }
        let host = TransientPaste.shared
        let rich = Data("{\\rtf1 original}".utf8)
        func reset() {
            CGEvent.inserted = []
            CGEvent.keyUps = 0
            CGEvent.keys = []
            CGEventSource.held = .maskCommand
            pasteboard.clearContents()
            pasteboard.setString("original", forType: .string)
            pasteboard.setData(rich, forType: .rtf)
        }

        reset()
        var before = 0, posted = 0, failed = 0
        let initial = pasteboard.changeCount
        suite.expect(!host.paste("expired", admit: { false }) && pasteboard.changeCount == initial,
                     "an expired key cannot reserve a paste or touch the clipboard")
        var nested = false
        let accepted = host.paste("outer", admit: {
            nested = host.paste("nested")
            return false
        })
        suite.expect(!accepted && !nested && pasteboard.changeCount == initial,
                     "an admission callback cannot start a second paste while deciding the first")
        suite.expect(host.paste("requested", willPostShortcut: { before += 1 },
                                didPostShortcut: { posted += 1 }, didFail: { failed += 1 }),
                     "the first paste is admitted")
        var claimed = false
        suite.expect(!host.paste("second", admit: { claimed = true; return true }) && !claimed,
                     "a pending paste rejects another insertion before claiming its key")
        pump { pasteboard.string(forType: .string) == "requested" }
        pasteboard.clearContents()
        pasteboard.setString("new copy", forType: .string)
        CGEventSource.held = []
        pump { posted + failed == 1 }
        suite.expect(CGEvent.inserted.isEmpty && CGEvent.keyUps == 0,
                     "a copy made while modifiers are held cancels both synthetic paste keys")
        suite.expect(before == 0 && posted == 0 && failed == 1,
                     "cancellation reports failure once without deleting a snippet trigger")
        RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.6))
        suite.expect(pasteboard.string(forType: .string) == "new copy",
                     "a cancelled paste does not restore over the newer copy")

        reset()
        before = 0; posted = 0; failed = 0
        suite.expect(host.paste("requested", willPostShortcut: { before += 1 },
                                didPostShortcut: { posted += 1 }, didFail: { failed += 1 }),
                     "cancellation releases the paste admission flag")
        pump { pasteboard.string(forType: .string) == "requested" }
        CGEventSource.held = []
        pump { posted + failed == 1 }
        suite.expect(CGEvent.inserted == ["requested"] && CGEvent.keyUps == 1,
                     "an unchanged pasteboard delivers the requested text and a balanced key pair")
        suite.expect(before == 1 && posted == 1 && failed == 0,
                     "a successful paste invokes its callbacks once")
        pump { pasteboard.string(forType: .string) == "original" }
        suite.expect(pasteboard.string(forType: .string) == "original",
                     "successful paste still restores the original clipboard")

        suite.expect(pasteboard.data(forType: .rtf) == rich,
                     "successful paste preserves the original rich-text flavor")

        reset()
        failed = 0
        let previous = pasteboard.changeCount
        _ = host.paste("old variable", expectedChangeCount: previous, didFail: { failed += 1 })
        pasteboard.clearContents()
        pasteboard.setString("newer", forType: .string)
        let newer = pasteboard.changeCount
        pump { failed == 1 || pasteboard.changeCount != newer }
        suite.expect(failed == 1 && pasteboard.changeCount == newer && CGEvent.keys.isEmpty,
                     "a clipboard variable that changed before the lane ran never replaces the new copy")

        for stage in ["ready", "timeout", "modifiers"] {
            reset()
            CGEventSource.held = []
            before = 0; posted = 0; failed = 0
            var hasCompletion = true
            var deletes = 0
            let lane = GeneralPasteboardAccess.shared
            lane.beforeOwnerRead = { hasCompletion = false }
            _ = host.paste("one\ntwo", prepareShortcut: {
                deletes = hasCompletion ? 2 : 1
                if stage == "timeout" { lane.expireNextRead = true }
                if stage == "modifiers" { CGEventSource.held = .maskCommand }
                return true
            }, canPostShortcut: { true }, willPostShortcut: { before += deletes },
               didPostShortcut: { posted += 1 }, didFail: { failed += 1 })
            pump { posted + failed == 1 }
            let sent = stage == "ready" ? 1 : 0
            suite.expect(deletes == 1 && before == sent && posted == sent && failed == 1 - sent
                         && CGEvent.keys.count == sent * 2,
                         "an old completion cannot cost an extra backspace and a late \(stage) check can veto both keys")
            pump { pasteboard.string(forType: .string) == "original" }
            suite.expect(pasteboard.data(forType: .rtf) == rich, "the final check preserves the original clipboard")
        }

        for stage in ["selection", "clipboard", "completion", "key creation", "before send"] {
            reset()
            before = 0; posted = 0; failed = 0
            var current = true
            CGEvent.onCreation = { if stage == "key creation" { current = false } }
            let admitted = host.paste("line\ntwo", prepareShortcut: {
                if stage == "clipboard" {
                    pasteboard.clearContents()
                    pasteboard.setString("new copy", forType: .string)
                }
                return stage != "selection"
            }, refreshSelectionIfNeeded: {
                guard stage == "completion" else { return false }
                pasteboard.clearContents()
                pasteboard.setString("new copy", forType: .string)
                return true
            }, canPostShortcut: { current }, willPostShortcut: {
                before += 1
                if stage == "before send" { current = false }
            }, didPostShortcut: { posted += 1 }, didFail: { failed += 1 })
            pump { pasteboard.string(forType: .string) == "line\ntwo" }
            CGEventSource.held = []
            pump { posted + failed == 1 }
            CGEvent.onCreation = nil
            suite.expect(admitted && failed == 1 && posted == 0 && CGEvent.keys.isEmpty
                         && before == (stage == "before send" ? 1 : 0),
                         "cancellation during \(stage) never posts a shortcut or starts a late deletion")
            if stage == "clipboard" || stage == "completion" {
                RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.6))
                suite.expect(pasteboard.string(forType: .string) == "new copy",
                             "a copy made during selection survives cancellation")
            } else {
                pump { pasteboard.string(forType: .string) == "original" }
                suite.expect(pasteboard.string(forType: .string) == "original"
                             && pasteboard.data(forType: .rtf) == rich,
                             "cancellation during \(stage) restores all original flavors")
            }
        }

        historyPaste(suite)

        reset()
        CGEventSource.held = []
        posted = 0; failed = 0
        suite.expect(host.paste("snippet", didPostShortcut: { posted += 1 }), "the snippet starts")
        pump { posted == 1 }
        let center = NotificationCenter()
        let request = ClipboardHistoryPasteRequest(workspace: center, local: center, distributed: center)
        host.pasteHistoryText("refused", targetPID: 902, expectedChangeCount: pasteboard.changeCount,
                              request: request, isCurrent: { true }, didFail: { failed += 1 })
        pump { pasteboard.string(forType: .string) == "original" }
        suite.expect(failed == 1 && CGEvent.inserted == ["snippet"] && pasteboard.data(forType: .rtf) == rich,
                     "a rejected history pick cannot cancel a pending snippet restore")

        reset()
        posted = 0; failed = 0
        suite.expect(host.paste("requested", didPostShortcut: { posted += 1 }, didFail: { failed += 1 }),
                     "another normal paste is admitted")
        pump { pasteboard.string(forType: .string) == "requested" }
        CGEventSource.held = []
        pump { posted == 1 }
        pasteboard.clearContents()
        pasteboard.setString("copy after paste", forType: .string)
        RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.6))
        suite.expect(CGEvent.inserted == ["requested"] && failed == 0
                     && pasteboard.string(forType: .string) == "copy after paste",
                     "a copy after delivery is preserved by the existing restore guard")

        // A snippet's line breaks, also at its very end (issue #4863), reach
        // the paste as they are and leave the clipboard as it was.
        for text in ["Line One\nLine Two", "A line of text,\n", "A line of text,\n\n"] {
            reset()
            before = 0; posted = 0; failed = 0
            suite.expect(host.paste(text, willPostShortcut: { before += 1 },
                                    didPostShortcut: { posted += 1 }, didFail: { failed += 1 }),
                         "a paste of \(text.debugDescription) is admitted")
            CGEventSource.held = []
            pump { posted + failed == 1 }
            suite.expect(CGEvent.inserted == [text] && before == 1 && posted == 1 && failed == 0,
                         "\(text.debugDescription) is pasted with every line break")
            pump { pasteboard.string(forType: .string) == "original" }
            suite.expect(pasteboard.string(forType: .string) == "original"
                         && pasteboard.data(forType: .rtf) == rich,
                         "the clipboard is restored after pasting \(text.debugDescription)")
        }

        reset()
        let provider = PromisedImage()
        let item = NSPasteboardItem()
        item.setDataProvider(provider, forTypes: [.png])
        pasteboard.clearContents()
        pasteboard.writeObjects([item])
        let originalCount = pasteboard.changeCount
        before = 0; posted = 0; failed = 0
        suite.expect(host.pasteCurrentContents(willPostShortcut: { before += 1 },
                                               didPostShortcut: { posted += 1 },
                                               didFail: { failed += 1 }),
                     "promised media can use the shared paste path")
        CGEventSource.held = []
        pump { posted + failed == 1 }
        suite.expect(before == 1 && posted == 1 && failed == 0 && CGEvent.keyUps == 1,
                     "unchanged media forwards a balanced paste without conversion")
        suite.expect(provider.reads == 0 && pasteboard.changeCount == originalCount,
                     "media forwarding neither reads promised bytes nor changes the pasteboard")

        reset()
        before = 0; posted = 0; failed = 0
        let captures = GeneralPasteboardAccess.shared.completions
        suite.expect(host.pasteCurrentContents(willPostShortcut: { before += 1 },
                                               didPostShortcut: { posted += 1 },
                                               didFail: { failed += 1 }),
                     "forwarding releases admission after completion")
        pump { GeneralPasteboardAccess.shared.completions > captures }
        pasteboard.clearContents()
        pasteboard.setString("new media copy", forType: .string)
        CGEventSource.held = []
        pump { posted + failed == 1 }
        suite.expect(before == 0 && posted == 0 && failed == 1
                     && CGEvent.inserted.isEmpty && CGEvent.keyUps == 0,
                     "a copy during forwarding cancels before callbacks or synthetic keys")
        suite.expect(pasteboard.string(forType: .string) == "new media copy",
                     "cancelled forwarding preserves the newer clipboard")

        // The paste presses the key that types V with Command on the current
        // keyboard. The QWERTY V key is another shortcut on some layouts, and
        // there the app in front never saw a paste (issue #4683).
        defer { GlobalShortcut.refreshLayoutLabels() }
        if let us = layoutData(for: "com.apple.keylayout.US"),
           let turkish = layoutData(for: "com.apple.keylayout.Turkish") {
            for duringSelection in [true, false] {
                GlobalShortcut.refreshLayoutLabels(layoutData: turkish)
                reset()
                posted = 0; failed = 0
                CGEventSource.held = []
                let accepted = host.paste("line\ntwo", prepareShortcut: {
                    if duringSelection { GlobalShortcut.refreshLayoutLabels(layoutData: us) }
                    return true
                }, canPostShortcut: { true }, willPostShortcut: {
                    if !duringSelection { GlobalShortcut.refreshLayoutLabels(layoutData: us) }
                }, didPostShortcut: { posted += 1 }, didFail: { failed += 1 })
                pump { posted + failed == 1 }
                let v = CGKeyCode(kVK_ANSI_V)
                suite.expect(accepted && CGEvent.keys == (duringSelection ? [v, v] : [])
                             && posted == (duringSelection ? 1 : 0) && failed == (duringSelection ? 0 : 1),
                             "a switch from Turkish F to US cannot turn the pending paste into Command-C")
                pump { pasteboard.string(forType: .string) == "original" }
                suite.expect(pasteboard.data(forType: .rtf) == rich, "a layout change preserves the clipboard")
            }
        }
        for (identifier, name, key) in [
            ("com.apple.keylayout.US", "U.S.", kVK_ANSI_V),
            ("com.apple.keylayout.Dvorak", "Dvorak", kVK_ANSI_Period),
            ("com.apple.keylayout.DVORAK-QWERTYCMD", "Dvorak with QWERTY Command", kVK_ANSI_V),
            ("com.apple.keylayout.Dvorak-Right", "right-handed Dvorak", kVK_ANSI_Comma),
            ("com.apple.keylayout.Turkish", "Turkish F", kVK_ANSI_C),
            ("com.apple.keylayout.Russian", "Russian", kVK_ANSI_V),
        ] {
            guard let layout = layoutData(for: identifier) else {
                suite.expect(false, "the \(name) keyboard layout is unavailable")
                continue
            }
            GlobalShortcut.refreshLayoutLabels(layoutData: layout)
            reset()
            CGEvent.destinations = []
            ClipboardHistoryService.preparePasteShortcut(to: 719)?()
            suite.expect(CGEvent.keys == [CGKeyCode(key), CGKeyCode(key)] && CGEvent.commands
                         && CGEvent.destinations == [719, 719], "history directs both layout-aware keys on \(name)")
            reset()
            posted = 0; failed = 0
            suite.expect(host.paste("line one\nline two", didPostShortcut: { posted += 1 },
                                    didFail: { failed += 1 }),
                         "a paste on \(name) is admitted")
            CGEventSource.held = []
            pump { posted + failed == 1 }
            suite.expect(CGEvent.keys == [CGKeyCode(key), CGKeyCode(key)]
                         && CGEvent.inserted == ["line one\nline two"] && posted == 1 && failed == 0,
                         "on \(name), the paste presses and releases the key that is Command-V there")
        }
        pump { pasteboard.string(forType: .string) == "original" }
    }
}
