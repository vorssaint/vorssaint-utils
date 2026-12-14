// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import AudioToolbox
import Carbon.HIToolbox
import CoreGraphics

/// Text snippets: typing a trigger replaces it with its expansion, with
/// {{date}}, {{time}}, {{datetime}} and {{clipboard}} filled in. The key tap,
/// the observers and the snippet cache only exist while the feature is on;
/// off means nothing lives. Requires Accessibility (the tap).
final class TextSnippetService {
    static let shared = TextSnippetService()

    /// Marks our own synthetic events so the tap never re-processes them.
    private static let syntheticMarker = OwnKeyEvent.textSnippetMarker

    // The tap callback and its mutable text state live off the main thread so
    // demanding foreground apps cannot turn a main-thread stall into queued
    // keyboard input for the whole session.
    private let tapLifecycleLock = NSLock()
    private var tap: CFMachPort?
    private var tapRunLoop: CFRunLoop?
    private var tapThread: Thread?
    private var shouldStopTapThread = false
    private var pendingTapRestart = false
    private var activationObserver: NSObjectProtocol?
    private let inputLock = NSLock()
    private var buffer = ""
    private var inputGeneration = 0
    private var bufferTarget: Int64 = 0
    private var libraryVisible = false
    private var commandBarVisible = false
    /// Registered once when the preferences change, so no expansion pays
    /// for the file read. nil means no sound plays.
    private var expansionSound: AlertSound?
    /// Split by expansion mode at load time; the tap callback only scans.
    private var immediateSnippets: [TextSnippet] = []
    private var delimiterSnippets: [TextSnippet] = []

    private init() {
        SessionActivity.shared.onChange { [weak self] _ in self?.syncWithPreferences() }
    }

    var isRunning: Bool { tapLifecycleLock.withLock { tap != nil } }

    func syncWithPreferences() {
        let enabled = AppFeature.textSnippets.isAvailable
            && UserDefaults.standard.bool(forKey: DefaultsKey.textSnippetsEnabled)
        reloadSnippets()
        let hasWork = inputLock.withLock {
            !(immediateSnippets.isEmpty && delimiterSnippets.isEmpty)
        }
        syncExpansionSound(featureEnabled: enabled)
        if SessionActivitySupport.tapShouldRun(featureWanted: enabled && hasWork,
                                               accessibilityGranted: AXIsProcessTrusted(),
                                               sessionIsActive: SessionActivity.shared.isActive) {
            let libraryIsVisible = SnippetLibraryService.shared.isVisible
            let commandBarIsVisible = AppFeature.commandBar.isAvailable
                && CommandBarService.shared.isVisible
            inputLock.withLock {
                libraryVisible = libraryIsVisible
                commandBarVisible = commandBarIsVisible
            }
            start()
        } else {
            stop()
        }
    }

    /// Plays the sound an expansion would play, for the picker's preview.
    /// Plays the retained one, so the preview cannot demonstrate a sound
    /// other than the one that will fire; it resolves for itself only
    /// when nothing is retained, which is when the feature is off.
    func previewExpansionSound() {
        let retained = inputLock.withLock { expansionSound }
        (retained ?? Self.preferredExpansionSound())?.play()
    }

    /// The sound the stored preference resolves to. Both the preview and
    /// the armed sound come through here, so they cannot disagree about
    /// which name wins when the stored one is not available.
    private static func preferredExpansionSound() -> AlertSound? {
        TextSnippetSupport.resolvedSoundName(
            stored: UserDefaults.standard.string(forKey: DefaultsKey.snippetSoundName))
            .flatMap { AlertSound(name: $0) }
    }

    /// Picks up a change to the sound preferences on their own. The picker
    /// fires on every arrow-key move through the list, and going through
    /// syncWithPreferences would reload every snippet and tear down and
    /// rebuild the event tap each time.
    ///
    /// `featureEnabled` is whether text snippets are on at all. Passed in
    /// by syncWithPreferences, which has already worked it out, so the two
    /// cannot answer that question differently.
    func syncExpansionSound(featureEnabled: Bool? = nil) {
        let featureOn = featureEnabled ?? (AppFeature.textSnippets.isAvailable
            && UserDefaults.standard.bool(forKey: DefaultsKey.textSnippetsEnabled))
        let soundEnabled = featureOn
            && UserDefaults.standard.bool(forKey: DefaultsKey.snippetSoundEnabled)
        let sound = soundEnabled ? Self.preferredExpansionSound() : nil
        inputLock.withLock { expansionSound = sound }
    }

    func suspend() { stop() }

    func setLibraryVisible(_ visible: Bool) {
        inputLock.withLock {
            libraryVisible = visible
            if visible { resetBufferLocked() }
        }
    }

    func setCommandBarVisible(_ visible: Bool) {
        inputLock.withLock {
            commandBarVisible = visible
            if visible { resetBufferLocked() }
        }
    }

    /// Reloads the stored snippets; called by the settings page after edits.
    private func reloadSnippets() {
        let all = TextSnippetSupport.decode(
            UserDefaults.standard.data(forKey: DefaultsKey.textSnippets))
        inputLock.withLock {
            inputGeneration += 1
            immediateSnippets = all.filter { $0.enabled && $0.expansion == .immediate }
            delimiterSnippets = all.filter { $0.enabled && $0.expansion == .afterDelimiter }
        }
    }

    private func start() {
        let thread = tapLifecycleLock.withLock { () -> Thread? in
            if tapThread != nil {
                if shouldStopTapThread { pendingTapRestart = true }
                return nil
            }
            shouldStopTapThread = false
            pendingTapRestart = false
            let thread = Thread { [weak self] in self?.runEventTap() }
            thread.name = "Vorssaint Text Expansion"
            thread.qualityOfService = .userInteractive
            tapThread = thread
            return thread
        }
        thread?.start()
    }

    private func stop() {
        let snapshot = tapLifecycleLock.withLock {
            () -> (runLoop: CFRunLoop?, tap: CFMachPort?, threadExists: Bool) in
            shouldStopTapThread = true
            pendingTapRestart = false
            return (tapRunLoop, tap, tapThread != nil)
        }
        if let tap = snapshot.tap { CGEvent.tapEnable(tap: tap, enable: false) }
        if let runLoop = snapshot.runLoop {
            CFRunLoopPerformBlock(runLoop, CFRunLoopMode.commonModes.rawValue) {
                CFRunLoopStop(runLoop)
            }
            CFRunLoopWakeUp(runLoop)
        } else if !snapshot.threadExists {
            tapLifecycleLock.withLock {
                shouldStopTapThread = false
                tapThread = nil
            }
        }
        if let activationObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(activationObserver)
            self.activationObserver = nil
        }
        resetBuffer()
    }

    private func runEventTap() {
        autoreleasepool {
            let runLoop = CFRunLoopGetCurrent()
            tapLifecycleLock.withLock { tapRunLoop = runLoop }
            guard !tapLifecycleLock.withLock({ shouldStopTapThread }) else {
                if clearEventTapThread() { startOnMain() }
                return
            }

            let mask: CGEventMask = (1 << CGEventType.keyDown.rawValue)
                | (1 << CGEventType.leftMouseDown.rawValue)
                | (1 << CGEventType.rightMouseDown.rawValue)
            guard let tap = CGEvent.tapCreate(
                tap: .cgSessionEventTap,
                place: .headInsertEventTap,
                options: .defaultTap,
                eventsOfInterest: mask,
                callback: { _, type, event, userInfo in
                    guard let userInfo else { return Unmanaged.passUnretained(event) }
                    let service = Unmanaged<TextSnippetService>.fromOpaque(userInfo)
                        .takeUnretainedValue()
                    return service.handle(type: type, event: event)
                },
                userInfo: Unmanaged.passUnretained(self).toOpaque()
            ) else {
                _ = clearEventTapThread()
                return
            }

            let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
            tapLifecycleLock.withLock { self.tap = tap }
            CFRunLoopAddSource(runLoop, source, .commonModes)
            CGEvent.tapEnable(tap: tap, enable: true)
            DispatchQueue.main.async { [weak self] in self?.tapDidStart(tap) }

            if tapLifecycleLock.withLock({ shouldStopTapThread }) {
                CGEvent.tapEnable(tap: tap, enable: false)
            } else {
                CFRunLoopRun()
            }

            CGEvent.tapEnable(tap: tap, enable: false)
            CFRunLoopRemoveSource(runLoop, source, .commonModes)
            CFMachPortInvalidate(tap)
            if clearEventTapThread() { startOnMain() }
        }
    }

    private func clearEventTapThread() -> Bool {
        tapLifecycleLock.withLock {
            let shouldRestart = pendingTapRestart
            tap = nil
            tapRunLoop = nil
            tapThread = nil
            shouldStopTapThread = false
            pendingTapRestart = false
            return shouldRestart
        }
    }

    private func startOnMain() {
        DispatchQueue.main.async { [weak self] in self?.start() }
    }

    private func tapDidStart(_ startedTap: CFMachPort) {
        let active = tapLifecycleLock.withLock {
            tap === startedTap && !shouldStopTapThread
        }
        guard active, activationObserver == nil else { return }
        // Switching apps invalidates whatever was half-typed there.
        activationObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] note in
            // Not when the Accessibility Keyboard itself comes forward: pressing
            // one of its keys is typing into the app you were already in, so the
            // buffer has to survive it. Otherwise this clears what the mouse-down
            // branch above just took care to keep.
            if let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
               app.bundleIdentifier == AssistiveKeyboard.bundleID {
                return
            }
            self?.resetBuffer()
        }
    }

    private func resetBuffer() {
        inputLock.withLock { resetBufferLocked() }
    }

    private func resetBufferLocked() {
        buffer = ""
        bufferTarget = 0
        inputGeneration += 1
    }

    // MARK: - Tap

    private func handle(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            resetBuffer()
            // stop() switches the tap off itself, and that is reported here
            // like a disable by the system. A stop under way has nothing to
            // recover: syncing would start the tap again under a suspend().
            let currentTap = tapLifecycleLock.withLock { shouldStopTapThread ? nil : tap }
            if SessionActivity.shared.isActive, AXIsProcessTrusted(), let currentTap {
                CGEvent.tapEnable(tap: currentTap, enable: true)
            } else if currentTap != nil {
                DispatchQueue.main.async { [weak self] in self?.syncWithPreferences() }
            }
            return Unmanaged.passUnretained(event)
        }
        // Clicks move the caret somewhere unknown; the half-typed trigger is
        // no longer where the deletes would land. A click on the Accessibility
        // Keyboard is the exception: there the mouse is how a key is pressed,
        // so the click types a character and leaves the caret alone. Window
        // enumeration is skipped when the keyboard is not running.
        if type == .leftMouseDown || type == .rightMouseDown {
            if !AssistiveKeyboard.ownsPoint(event.location) { resetBuffer() }
            return Unmanaged.passUnretained(event)
        }
        guard type == .keyDown else { return Unmanaged.passUnretained(event) }
        // Never react to our own synthetic typing.
        guard event.getIntegerValueField(.eventSourceUserData) != Self.syntheticMarker else {
            return Unmanaged.passUnretained(event)
        }
        // Password fields: the system enables secure input; typing there must
        // stay exactly as typed, and the buffer must not remember any of it.
        guard !IsSecureEventInputEnabled() else {
            resetBuffer()
            return Unmanaged.passUnretained(event)
        }
        // Visibility is mirrored behind the same lock as the buffer, so this
        // callback never has to ask AppKit or wait for the main thread.
        var target = event.getIntegerValueField(.eventTargetUnixProcessID)
        let generation = inputLock.withLock { () -> Int? in
            guard !libraryVisible, !commandBarVisible else { return nil }
            // Any later key, including Delete, may move the caret or replace
            // the trigger. Never edit it or send a fallback after that key.
            inputGeneration &+= 1
            // App activation notifications can be stuck behind the same
            // main-thread work as an expansion. Use the key's PID when known.
            if target > 0 {
                if bufferTarget > 0, target != bufferTarget { resetBufferLocked() }
                bufferTarget = target
            } else if !buffer.isEmpty {
                // A final key without a PID must not redirect a known prefix.
                target = bufferTarget
            } else {
                bufferTarget = 0
            }
            return inputGeneration
        }
        guard let generation else { return Unmanaged.passUnretained(event) }
        // Shortcuts are commands, not text.
        if !event.flags.intersection([.maskCommand, .maskControl]).isEmpty {
            resetBuffer()
            return Unmanaged.passUnretained(event)
        }

        let keyCode = Int(event.getIntegerValueField(.keyboardEventKeycode))
        switch keyCode {
        case kVK_Delete:
            inputLock.withLock {
                if !buffer.isEmpty { buffer.removeLast() }
            }
            return Unmanaged.passUnretained(event)
        case kVK_LeftArrow, kVK_RightArrow, kVK_UpArrow, kVK_DownArrow, kVK_Escape,
             kVK_Home, kVK_End, kVK_PageUp, kVK_PageDown, kVK_ForwardDelete:
            resetBuffer()
            return Unmanaged.passUnretained(event)
        default:
            break
        }

        var length = 0
        var characters = [UniChar](repeating: 0, count: 4)
        event.keyboardGetUnicodeString(maxStringLength: 4, actualStringLength: &length, unicodeString: &characters)
        guard length > 0 else { return Unmanaged.passUnretained(event) }
        let typed = String(utf16CodeUnits: characters, count: length)

        if let first = typed.first, TextSnippetSupport.delimiters.contains(first) {
            // A delimiter can complete an afterDelimiter trigger. The typed
            // delimiter is swallowed and kept after the replacement, either
            // in the same paste or as the original key after typed injection.
            let matched = inputLock.withLock { () -> (snippet: TextSnippet, deleteCount: Int, typedTrigger: String)? in
                let match = TextSnippetSupport.expansionMatch(buffer: buffer,
                                                              expansion: .afterDelimiter,
                                                              snippets: delimiterSnippets,
                                                              swallowed: "")
                buffer = ""
                return match
            }
            if let matched {
                return expand(matched.snippet,
                              generation: generation, target: target,
                              deleteCount: matched.deleteCount,
                              typedTrigger: matched.typedTrigger,
                              trailingKeyCode: CGKeyCode(keyCode),
                              trailingFlags: event.flags,
                              trailingText: typed,
                              failureKeyCode: CGKeyCode(keyCode),
                              failureFlags: event.flags)
                    ? nil
                    : Unmanaged.passUnretained(event)
            }
            return Unmanaged.passUnretained(event)
        }

        let matched = inputLock.withLock { () -> (snippet: TextSnippet, deleteCount: Int, typedTrigger: String)? in
            buffer = TextSnippetSupport.bufferAppending(buffer, typed: typed)
            let match = TextSnippetSupport.expansionMatch(buffer: buffer,
                                                          expansion: .immediate,
                                                          snippets: immediateSnippets,
                                                          swallowed: typed)
            if match != nil { buffer = "" }
            return match
        }
        if let matched {
            // Suppress the final trigger event once the replacement path has
            // accepted it. A busy transient paste fails open to normal typing.
            return expand(matched.snippet,
                          generation: generation, target: target,
                          deleteCount: matched.deleteCount,
                          typedTrigger: matched.typedTrigger,
                          trailingKeyCode: nil,
                          trailingFlags: [],
                          trailingText: "",
                          failureKeyCode: CGKeyCode(keyCode),
                          failureFlags: event.flags)
                ? nil
                : Unmanaged.passUnretained(event)
        }
        return Unmanaged.passUnretained(event)
    }

    // MARK: - Expansion

    @discardableResult
    private func expand(_ snippet: TextSnippet,
                        generation: Int, target: Int64,
                        deleteCount: Int,
                        typedTrigger: String,
                        trailingKeyCode: CGKeyCode?,
                        trailingFlags: CGEventFlags,
                        trailingText: String,
                        failureKeyCode: CGKeyCode?,
                        failureFlags: CGEventFlags = []) -> Bool {
        let didExpand = expansionSoundCue()
        let post = { [self] (pending: () -> Bool, commit: (Bool) -> Bool) -> Bool in
            guard let app = NSWorkspace.shared.frontmostApplication else { return false }
            let window = MainActor.assumeIsolated { NSApp.keyWindow }
            let pid = window == nil ? app.processIdentifier : getpid()
            let isCurrent = {
                NSWorkspace.shared.frontmostApplication == app
                    && MainActor.assumeIsolated { NSApp.keyWindow === window }
                    && SessionActivity.shared.isActive && !IsSecureEventInputEnabled()
                    && self.tapLifecycleLock.withLock { self.tap != nil && !self.shouldStopTapThread }
                    && self.inputLock.withLock { self.inputGeneration == generation }
            }
            guard (target <= 0 || target == Int64(pid)), isCurrent(), pending() else { return false }
            // Variable expansion is decided while the triggering event still
            // belongs to this callback. Only an explicit clipboard variable
            // pays for a synchronous read; the multiline write itself runs on
            // the shared pasteboard lane.
            let board = TextSnippetSupport.needsClipboard(snippet.replacement) ? NSPasteboard.general : nil
            let count = board?.changeCount
            guard pending() else { return false }
            let clipboard = board?.string(forType: .string)
            guard pending(), isCurrent() else { return false }
            let text = TextSnippetSupport.expand(
                snippet.replacement,
                date: Date(),
                clipboard: clipboard
            )
            return Self.postExpansion(deleteCount: deleteCount,
                                      typedTrigger: typedTrigger,
                                      text: text,
                                      trailingKeyCode: trailingKeyCode,
                                      trailingFlags: trailingFlags,
                                      trailingText: trailingText,
                                      failureKeyCode: failureKeyCode,
                                      failureFlags: failureFlags,
                                      expectedClipboardCount: count,
                                      commit: { pending() && board?.changeCount == count && isCurrent() && commit(true) },
                                      isCurrent: isCurrent,
                                      didExpand: didExpand)
        }
        if Thread.isMainThread { return post({ true }, { _ in true }) }
        return MainThreadGate.mainQueue.runDeciding { pending, commit in
            _ = post(pending, commit)
        }
    }

    /// Hung off the replacement going out rather than off `postExpansion`'s
    /// return value: a transient paste reports success as soon as it reaches
    /// the pasteboard lane, so its return cannot tell a paste that went out
    /// from one that failed open to typing. It also keeps the sound behind
    /// the paste instead of ahead of it, since the shortcut waits for the
    /// modifiers to come up.
    ///
    /// Nil when no sound is retained, which is when the feature is off.
    private func expansionSoundCue() -> (() -> Void)? {
        guard let sound = inputLock.withLock({ expansionSound }) else { return nil }
        return {
            // Async because the typed path calls this while the tap callback
            // may still be blocked on the main queue, and asking the sound
            // server to play is a round trip that must not sit inside the
            // window macOS disables the tap for.
            DispatchQueue.main.async { sound.play() }
        }
    }

    /// Whether one of this app's windows takes the keys. A panel that never
    /// activates the app, like the island's scratchpad, is key while the app
    /// behind it stays frontmost, and that app's field is not where the
    /// backspaces land. AppKit is read on the main thread, where both
    /// expansion paths post their backspaces; anywhere else counts as ours,
    /// so no other app is asked.
    private static var ownWindowIsKey: Bool {
        guard Thread.isMainThread else { return true }
        return MainActor.assumeIsolated { NSApp.keyWindow != nil }
    }

    /// Also the snippet library's insertion path (deleteCount 0): one typing
    /// routine, one synthetic marker, one set of quirks. `typedTrigger` is
    /// the text the `deleteCount` backspaces clear.
    @discardableResult
    static func postExpansion(deleteCount: Int,
                              typedTrigger: String,
                              text: String,
                              trailingKeyCode: CGKeyCode?,
                              trailingFlags: CGEventFlags,
                              trailingText: String = "",
                              failureKeyCode: CGKeyCode? = nil,
                              failureFlags: CGEventFlags = [],
                              expectedClipboardCount: Int? = nil,
                              commit: () -> Bool = { true },
                              isCurrent checkTarget: (() -> Bool)? = nil,
                              didExpand: (() -> Void)? = nil) -> Bool {
        // Insertions from the library have no tap ticket. Pin their target
        // here as well, before the paste waits for the modifiers to come up.
        let isCurrent: () -> Bool
        if let checkTarget {
            isCurrent = checkTarget
        } else {
            let own = ownWindowIsKey
            let pid = own ? nil : NSWorkspace.shared.frontmostApplication?.processIdentifier
            isCurrent = {
                ownWindowIsKey == own && (own || NSWorkspace.shared.frontmostApplication?.processIdentifier == pid)
            }
        }
        guard let source = CGEventSource(stateID: .hidSystemState) else { return false }
        source.userData = syntheticMarker

        @discardableResult
        func postKey(_ keyCode: CGKeyCode, flags: CGEventFlags = [], text: [UInt16]? = nil) -> Bool {
            guard let down = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: true),
                  let up = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: false)
            else { return false }
            for event in [down, up] {
                if let text {
                    event.keyboardSetUnicodeString(stringLength: text.count, unicodeString: text)
                } else {
                    event.flags = flags
                }
            }
            guard isCurrent() else { return false }
            down.post(tap: .cghidEventTap)
            up.post(tap: .cghidEventTap)
            return true
        }
        // Share the field's time budget across all selection reads.
        let selectionBudget: TimeInterval = 0.15
        func backspaceCount(timeout: TimeInterval) -> Int {
            guard deleteCount > 0 else { return 0 }
            guard timeout > 0 else { return deleteCount }
            let app = ownWindowIsKey ? nil : NSWorkspace.shared.frontmostApplication
            let selection = app.flatMap {
                SelectedTextReader.focusedTextSelection(processID: $0.processIdentifier, timeout: timeout)
            }
            return TextSnippetSupport.triggerDeleteCount(
                deleteCount, typed: typedTrigger,
                focusedSelection: selection.map { (range: $0.range, textLength: $0.textLength) }
            ) { selection?.text(in: $0) }
        }

        func postDeletes(_ count: Int) -> Bool {
            for _ in 0..<count {
                guard postKey(CGKeyCode(kVK_Delete)) else { return false }
            }
            return true
        }

        if TextSnippetSupport.requiresPaste(text) {
            let payload = TextSnippetSupport.pastePayload(text: text, trailingText: trailingText)
            // Plain-text paste on Command-V would take this paste for a press
            // of its own shortcut, with the trigger already erased.
            var count = 0
            var selectionDeadline: TimeInterval = 0
            var started = false
            var cancelled = false
            var releasedPlainPaste = false
            return TransientPaste.shared.paste(
                payload,
                expectedChangeCount: expectedClipboardCount,
                admit: commit,
                prepareShortcut: {
                    guard isCurrent() else { return false }
                    selectionDeadline = ProcessInfo.processInfo.systemUptime + selectionBudget
                    count = backspaceCount(timeout: selectionBudget)
                    return isCurrent()
                },
                refreshSelectionIfNeeded: {
                    // A field can withdraw its completion without a keystroke.
                    // Spend only the remaining budget on the extra backspace.
                    guard count > deleteCount, isCurrent() else { return false }
                    let remaining = selectionDeadline - ProcessInfo.processInfo.systemUptime
                    count = backspaceCount(timeout: min(remaining, 0.02))
                    return true
                },
                canPostShortcut: { !cancelled && isCurrent() },
                willPostShortcut: {
                    started = true
                    guard postDeletes(count) else { cancelled = true; return }
                    releasedPlainPaste = PastePlainService.shared.releaseForStandardPaste()
                },
                didPostShortcut: {
                    if releasedPlainPaste { PastePlainService.shared.syncWithPreferences() }
                    didExpand?()
                },
                didFail: {
                    if releasedPlainPaste { PastePlainService.shared.syncWithPreferences() }
                    if !started, let failureKeyCode, isCurrent() { postKey(failureKeyCode, flags: failureFlags) }
                }
            )
        }

        // Typed injection instead of pasting: the clipboard stays untouched.
        // Keystroke events carry at most ~20 UTF-16 units reliably.
        let units = Array(text.utf16)
        let count = backspaceCount(timeout: selectionBudget)
        guard commit() else { return false }
        guard postDeletes(count) else { return true }
        var index = 0
        while index < units.count {
            guard isCurrent() else { return true }
            var end = min(index + 20, units.count)
            // Never split a surrogate pair across chunks: two lone halves in
            // separate events render as replacement characters in some apps.
            if end < units.count, UTF16.isLeadSurrogate(units[end - 1]) {
                end -= 1
            }
            guard postKey(0, text: Array(units[index..<end])) else { return true }
            index = end
        }

        if let trailingKeyCode {
            guard postKey(trailingKeyCode, flags: trailingFlags) else { return true }
        }
        didExpand?()
        return true
    }
}

/// One alert sound file registered with the system sound server, so it
/// plays the way the Mac's own alert sounds do: through the sound effects
/// output device, at the alert volume, with the screen flash Accessibility
/// can ask for in place of a sound. NSSound would play it on the default
/// output device at the main volume, ignoring all three.
private final class AlertSound {
    private let soundID: SystemSoundID

    init?(name: String) {
        var soundID: SystemSoundID = 0
        let url = TextSnippetSupport.soundFileURL(for: name) as CFURL
        guard AudioServicesCreateSystemSoundID(url, &soundID) == noErr else { return nil }
        self.soundID = soundID
    }

    deinit {
        AudioServicesDisposeSystemSoundID(soundID)
    }

    func play() {
        // The completion holds this instance until playback ends, so a
        // preview that resolved its own sound is not disposed mid-note.
        AudioServicesPlayAlertSoundWithCompletion(soundID) { withExtendedLifetime(self) {} }
    }
}
