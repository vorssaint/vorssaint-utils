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
    /// Moves on with every key, click and app switch that is not ours. A
    /// script's answer belongs to the caret it was asked for at, so it is
    /// inserted only while this still has the value the trigger left.
    private var scriptWait = SnippetScriptWait()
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
            if visible { buffer = "" }
        }
    }

    func setCommandBarVisible(_ visible: Bool) {
        inputLock.withLock {
            commandBarVisible = visible
            if visible { buffer = "" }
        }
    }

    /// Reloads the stored snippets; called by the settings page after edits.
    private func reloadSnippets() {
        // A script nobody saved on this Mac must not run off a trigger, and
        // its trigger must not insert the text meant for the script either.
        let all = TextSnippetSupport.decode(
            UserDefaults.standard.data(forKey: DefaultsKey.textSnippets))
            .filter { SnippetScriptApproval.allows($0) }
        inputLock.withLock {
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
                callback: { proxy, type, event, userInfo in
                    guard let userInfo else { return Unmanaged.passUnretained(event) }
                    let service = Unmanaged<TextSnippetService>.fromOpaque(userInfo)
                        .takeUnretainedValue()
                    return service.handle(type: type, event: event, proxy: proxy)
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
        inputLock.withLock {
            buffer = ""
            _ = scriptWait.moveOn()
        }
    }

    /// A key or a click ends the wait. Restore a withheld space first.
    private func endScriptWait(_ proxy: CGEventTapProxy) {
        guard let key = inputLock.withLock({ scriptWait.moveOn() }),
              !IsSecureEventInputEnabled() else { return }
        Self.post(key) { $0.tapPostEvent(proxy) }
    }

    private static func post(_ key: SnippetScriptWait.Key, through post: (CGEvent) -> Void) {
        let source = CGEventSource(stateID: .hidSystemState)
        source?.userData = syntheticMarker
        for down in [true, false] {
            guard let event = CGEvent(keyboardEventSource: source, virtualKey: key.code, keyDown: down) else { return }
            event.flags = key.flags
            post(event)
        }
    }

    // MARK: - Tap

    private func handle(type: CGEventType, event: CGEvent, proxy: CGEventTapProxy) -> Unmanaged<CGEvent>? {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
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
            if !AssistiveKeyboard.ownsPoint(event.location) {
                endScriptWait(proxy)
                resetBuffer()
            }
            return Unmanaged.passUnretained(event)
        }
        guard type == .keyDown else { return Unmanaged.passUnretained(event) }
        // Never react to our own synthetic typing.
        guard event.getIntegerValueField(.eventSourceUserData) != Self.syntheticMarker else {
            return Unmanaged.passUnretained(event)
        }
        endScriptWait(proxy)
        // Password fields: the system enables secure input; typing there must
        // stay exactly as typed, and the buffer must not remember any of it.
        guard !IsSecureEventInputEnabled() else {
            resetBuffer()
            return Unmanaged.passUnretained(event)
        }
        // Visibility is mirrored behind the same lock as the buffer, so this
        // callback never has to ask AppKit or wait for the main thread.
        guard !inputLock.withLock({ libraryVisible || commandBarVisible }) else {
            resetBuffer()
            return Unmanaged.passUnretained(event)
        }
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
            if let matched, let script = matched.snippet.script, script.output != .action {
                // Held back until the answer is in: a space would let the
                // field correct the trigger, and Tab and Return would leave
                // the field or send it.
                expand(matched.snippet, with: script, typedTrigger: matched.typedTrigger,
                       holding: .init(code: CGKeyCode(keyCode), flags: event.flags, text: typed))
                return nil
            }
            if let matched {
                return expand(matched.snippet,
                              deleteCount: matched.deleteCount,
                              typedTrigger: matched.typedTrigger,
                              trailingKeyCode: CGKeyCode(keyCode),
                              trailingFlags: event.flags,
                              trailingText: typed,
                              failureKeyCode: CGKeyCode(keyCode))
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
        if let matched, let script = matched.snippet.script, script.output != .action {
            expand(matched.snippet, with: script,
                   typedTrigger: matched.typedTrigger + typed, holding: nil)
            return Unmanaged.passUnretained(event)
        }
        if let matched {
            // Suppress the final trigger event once the replacement path has
            // accepted it. A busy transient paste fails open to normal typing.
            return expand(matched.snippet,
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

    /// Where the keys go right now, and whether they still go there later.
    /// Nil when there is nowhere to insert. Main thread only.
    private func currentDestination() -> (() -> (valid: Bool, pid: pid_t?))? {
        func keyWindow() -> ObjectIdentifier? {
            MainActor.assumeIsolated { NSApp.keyWindow.map(ObjectIdentifier.init) }
        }
        let window = keyWindow()
        let app = window == nil ? NSWorkspace.shared.frontmostApplication : nil
        guard window != nil || (app?.processIdentifier ?? 0) > 0,
              let started = tapLifecycleLock.withLock({ tap }) else { return nil }
        return {
            guard self.tapLifecycleLock.withLock({ self.tap === started && !self.shouldStopTapThread }),
                  SessionActivity.shared.isActive, !IsSecureEventInputEnabled(),
                  keyWindow() == window else { return (false, nil) }
            if window != nil { return (true, nil) }
            let current = NSWorkspace.shared.frontmostApplication
            return (current == app, current?.processIdentifier)
        }
    }

    /// Runs the script of a snippet that inserts something. The trigger stays
    /// in the field until the answer is there: a script that fails, or an
    /// answer that comes after the person moved on, takes nothing away.
    private func expand(_ snippet: TextSnippet, with script: TextSnippet.Script, typedTrigger: String,
                        holding key: SnippetScriptWait.Key?) {
        let wait = inputLock.withLock { scriptWait.begin(holding: key) }
        DispatchQueue.main.async { [self] in
            guard let destination = currentDestination() else {
                _ = inputLock.withLock { scriptWait.giveUp(wait) }
                return
            }
            Self.run(script, for: snippet,
                     deleteCount: typedTrigger.count, typedTrigger: typedTrigger,
                     trailing: script.output == .text ? key : nil,
                     destination: {
                         guard self.inputLock.withLock({ self.scriptWait.isCurrent(wait) }) else { return (false, nil) }
                         return destination()
                     },
                     claim: { self.inputLock.withLock { self.scriptWait.claim(wait) } },
                     didExpand: expansionSoundCue(),
                     didGiveUp: { valid in
                         guard let key = self.inputLock.withLock({ self.scriptWait.giveUp(wait) }), valid else { return }
                         Self.post(key) { $0.post(tap: .cghidEventTap) }
                     })
        }
    }

    /// Runs a snippet's script and inserts what it answers. Also the snippet
    /// library's path (deleteCount 0). `destination` says whether the answer
    /// may still go in. Main thread only.
    static func run(_ script: TextSnippet.Script, for snippet: TextSnippet,
                    deleteCount: Int = 0, typedTrigger: String = "",
                    trailing: SnippetScriptWait.Key? = nil,
                    destination: @escaping () -> (valid: Bool, pid: pid_t?),
                    claim: @escaping () -> Bool = { true },
                    didExpand: (() -> Void)? = nil,
                    didGiveUp: ((_ restoreSpace: Bool) -> Void)? = nil) {
        let target = destination()
        guard target.valid, SnippetScriptApproval.allows(snippet) else { didGiveUp?(false); return }
        // Focus can change without a key or click, even within the same app.
        let field = target.pid.flatMap { SelectedTextReader.focusedElement(processID: $0) }
        func stillFocused() -> (valid: Bool, pid: pid_t?) {
            let current = destination()
            guard current.valid, let pid = current.pid, let field else { return current }
            guard let now = SelectedTextReader.focusedElement(processID: pid), CFEqual(field, now)
            else { return (false, nil) }
            return current
        }
        withExpandedText(of: snippet) { input in
            guard stillFocused().valid else { didGiveUp?(false); return }
            SnippetScriptRunner.run(script, input: input) { outcome, keepsFile in
                func giveUp() {
                    keepsFile(false)
                    didGiveUp?(stillFocused().valid)
                }
                func insert(_ text: String, _ file: SnippetScriptFile?, attempt: Int = 0) {
                    guard destination().valid, attempt < 100 else { giveUp(); return }
                    // A held modifier would turn the insertion into shortcuts.
                    guard !TransientPaste.modifiersHeld else {
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.015) {
                            insert(text, file, attempt: attempt + 1)
                        }
                        return
                    }
                    let accepted = postExpansion(deleteCount: deleteCount, typedTrigger: typedTrigger,
                                                 text: text, file: file,
                                                 trailingKeyCode: trailing?.code,
                                                 trailingFlags: trailing?.flags ?? [],
                                                 trailingText: trailing?.text ?? "",
                                                 destination: stillFocused,
                                                 claim: claim,
                                                 didExpand: {
                                                     keepsFile(true)
                                                     didExpand?()
                                                 },
                                                 didNotExpand: giveUp)
                    if !accepted { giveUp() }
                }
                switch outcome {
                case .ran: break
                case .text(let text): insert(text, nil)
                case .file(let file): insert("", file)
                case .failed:
                    didGiveUp?(stillFocused().valid)
                    reportFailure()
                }
            }
        }
    }

    /// The snippet's text with its variables filled in, as the script gets it.
    /// The clipboard is read on its own lane: nothing here waits for a key.
    private static func withExpandedText(of snippet: TextSnippet, _ body: @escaping (String) -> Void) {
        let date = Date()
        guard TextSnippetSupport.needsClipboard(snippet.replacement) else {
            body(TextSnippetSupport.expand(snippet.replacement, date: date, clipboard: nil))
            return
        }
        GeneralPasteboardAccess.shared.async({
            NSPasteboard.general.string(forType: .string)
        }) { clipboard in
            body(TextSnippetSupport.expand(snippet.replacement, date: date, clipboard: clipboard))
        }
    }

    private static func reportFailure() {
        NSSound.beep()
        QuickToolHUD.show(icon: "exclamationmark.triangle",
                          message: FeatureStrings.commandBar(L10n.shared.language).scriptRunFailed)
    }

    @discardableResult
    private func expand(_ snippet: TextSnippet,
                        deleteCount: Int,
                        typedTrigger: String,
                        trailingKeyCode: CGKeyCode?,
                        trailingFlags: CGEventFlags,
                        trailingText: String,
                        failureKeyCode: CGKeyCode?,
                        failureFlags: CGEventFlags = []) -> Bool {
        let didExpand = expansionSoundCue()
        func post(pending: () -> Bool, commit: () -> Bool) -> Bool {
            guard pending() else { return false }
            // Remember the destination before resolving a variable or waiting
            // for promised data. A nonactivating panel owns its own keys.
            guard let destination = currentDestination(), pending() else { return false }

            // Only the trigger goes, with the key that completed it. The
            // script starts once the backspaces have had time to land, so one
            // that pastes by itself finds the field ready.
            if let script = snippet.script {
                return Self.postExpansion(deleteCount: deleteCount, typedTrigger: typedTrigger, text: "",
                                          trailingKeyCode: nil, trailingFlags: [],
                                          destination: destination, pending: pending, commit: commit,
                                          didExpand: {
                                              didExpand?()
                                              DispatchQueue.main.asyncAfter(deadline: .now() + 0.06) {
                                                  Self.run(script, for: snippet, destination: destination)
                                              }
                                          })
            }

            // Variable expansion is decided while the triggering event still
            // belongs to this callback. Only an explicit clipboard variable
            // pays for a synchronous read; the multiline write itself runs on
            // the shared pasteboard lane.
            let clipboard = TextSnippetSupport.needsClipboard(snippet.replacement)
                ? NSPasteboard.general.string(forType: .string)
                : nil
            guard pending() else { return false }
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
                                      destination: destination,
                                      pending: pending,
                                      commit: commit,
                                      didExpand: didExpand)
        }
        if Thread.isMainThread { return post(pending: { true }, commit: { true }) }
        // A late read leaves the key with the app. Once typing or a paste
        // has been accepted, a slow send must not also release that key.
        return MainThreadGate.mainQueue.runDeciding { pending, commit in
            _ = post(pending: pending, commit: { commit(true) })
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
    /// the text the `deleteCount` backspaces clear. A `file` is pasted in
    /// place of the text. `claim` has the last word before the trigger goes,
    /// on both insertion paths. `didNotExpand` handles a paste cancelled
    /// after admission.
    @discardableResult
    static func postExpansion(deleteCount: Int,
                              typedTrigger: String,
                              text: String,
                              file: SnippetScriptFile? = nil,
                              trailingKeyCode: CGKeyCode?,
                              trailingFlags: CGEventFlags,
                              trailingText: String = "",
                              failureKeyCode: CGKeyCode? = nil,
                              failureFlags: CGEventFlags = [],
                              destination: (() -> (valid: Bool, pid: pid_t?))? = nil,
                              pending: () -> Bool = { true },
                              commit: () -> Bool = { true },
                              claim: @escaping () -> Bool = { true },
                              didExpand: (() -> Void)? = nil,
                              didNotExpand: (() -> Void)? = nil) -> Bool {
        let source = CGEventSource(stateID: .hidSystemState)
        source?.userData = syntheticMarker

        func post(_ event: CGEvent) {
            event.post(tap: .cghidEventTap)
        }
        func postKey(_ keyCode: CGKeyCode, flags: CGEventFlags = [], allowed: () -> Bool = { true }) {
            for down in [true, false] {
                guard let event = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: down)
                else { return }
                event.flags = flags
                if down && !allowed() { return }
                post(event)
            }
        }
        // A paste takes the trigger before it waits. If we cannot create
        // the first Delete, leave the original key with the app instead.
        let delete = CGKeyCode(kVK_Delete)
        let firstDelete: (down: CGEvent, up: CGEvent)?
        if deleteCount > 0 {
            guard let down = CGEvent(keyboardEventSource: source, virtualKey: delete, keyDown: true),
                  let up = CGEvent(keyboardEventSource: source, virtualKey: delete, keyDown: false),
                  pending() else { return false }
            down.flags = []
            up.flags = []
            firstDelete = (down, up)
        } else {
            firstDelete = nil
        }

        // Asked right before the backspaces go out, so the count covers a
        // completion the field shows by then. Typing waits while the field
        // answers, so every question, up to five for a selection that looks
        // like a completion, shares one short time limit. Runs on the main
        // thread on the typed and the pasted path alike.
        @discardableResult
        func postDeletes(commit: () -> Bool = { true }) -> Bool {
            // Only ask the app we just checked. Never recheck after measuring
            // the selection, when a disappearing suggestion changes the count.
            let target = destination?()
            guard target?.valid != false else { return false }
            guard let firstDelete else { return true }
            let pid = target == nil && !ownWindowIsKey
                ? NSWorkspace.shared.frontmostApplication?.processIdentifier : target?.pid
            let selection = pid.flatMap {
                SelectedTextReader.focusedTextSelection(processID: $0, timeout: 0.15)
            }
            let count = TextSnippetSupport.triggerDeleteCount(
                deleteCount, typed: typedTrigger,
                focusedSelection: selection.map { (range: $0.range, textLength: $0.textLength) }
            ) { selection?.text(in: $0) }
            // The selection and its preceding text can both take us past
            // the deadline. Decide once, immediately before the first post.
            guard claim(), commit() else { return false }
            post(firstDelete.down)
            post(firstDelete.up)
            for _ in 1..<count { postKey(delete) }
            return true
        }

        if file != nil || TextSnippetSupport.requiresPaste(text) {
            let payload = TextSnippetSupport.pastePayload(text: text, trailingText: trailingText)
            func fallbackLabel() -> String? {
                guard trailingKeyCode == nil, let failureKeyCode else { return nil }
                return GlobalShortcut.layoutKeyLabel(for: Int64(failureKeyCode), usesCommand: false,
                                                     usesShift: failureFlags.contains(.maskShift),
                                                     capsLockOn: failureFlags.contains(.maskAlphaShift))
            }
            let label = fallbackLabel()
            guard destination?().valid != false else { return false }
            // Plain-text paste on Command-V would take this paste for a press
            // of its own shortcut, with the trigger already erased.
            var releasedPlainPaste = false
            func prepare() -> Bool {
                if let firstDelete {
                    firstDelete.down.timestamp = clock_gettime_nsec_np(CLOCK_UPTIME_RAW)
                    firstDelete.up.timestamp = firstDelete.down.timestamp
                }
                if postDeletes() { return true }
                didNotExpand?()
                return false
            }
            func willPost() {
                releasedPlainPaste = PastePlainService.shared.releaseForStandardPaste()
            }
            func didPost() {
                if releasedPlainPaste { PastePlainService.shared.syncWithPreferences() }
                didExpand?()
            }
            func didFail() {
                didNotExpand?()
                guard let failureKeyCode else { return }
                postKey(failureKeyCode, flags: failureFlags) {
                    fallbackLabel() == label && destination?().valid != false
                }
            }
            if let file {
                return TransientPaste.shared.paste(file, admit: commit, prepareShortcut: prepare,
                                                   willPostShortcut: willPost, didPostShortcut: didPost,
                                                   didFail: didFail)
            }
            return TransientPaste.shared.paste(payload, admit: commit, prepareShortcut: prepare,
                                               willPostShortcut: willPost, didPostShortcut: didPost,
                                               didFail: didFail)
        }

        if deleteCount > 0 {
            guard postDeletes(commit: commit) else { return false }
        } else if text.isEmpty {
            guard destination?().valid != false, commit() else { return false }
        }

        // Typed injection instead of pasting: the clipboard stays untouched.
        // Keystroke events carry at most ~20 UTF-16 units reliably.
        let units = Array(text.utf16)
        var index = 0
        while index < units.count {
            var end = min(index + 20, units.count)
            // Never split a surrogate pair across chunks: two lone halves in
            // separate events render as replacement characters in some apps.
            if end < units.count, UTF16.isLeadSurrogate(units[end - 1]) {
                end -= 1
            }
            let chunk = Array(units[index..<end])
            for down in [true, false] {
                let first = deleteCount == 0 && index == 0 && down
                guard let event = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: down) else {
                    if first { return false }
                    continue
                }
                event.keyboardSetUnicodeString(stringLength: chunk.count, unicodeString: chunk)
                // With a single-key trigger there was no Delete to claim it.
                if first && (destination?().valid == false || !commit()) { return false }
                post(event)
            }
            index = end
        }

        if let trailingKeyCode {
            postKey(trailingKeyCode, flags: trailingFlags)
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
