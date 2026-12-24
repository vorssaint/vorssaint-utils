// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import AVFoundation
import Carbon.HIToolbox
import CoreAudio
#if canImport(FluidAudio)
import FluidAudio
#endif
import OSLog

/// Double-tap ⌘ to listen; each utterance (speech up to a pause) is typed into the
/// frontmost app or run as a short command. A voice detector notices the pause and
/// NVIDIA's Parakeet model (see `ParakeetEngine`) turns the utterance into text, on the Mac.
final class VoiceTypingService {
    static let shared = VoiceTypingService()
    private static let log = Logger(subsystem: Bundle.main.bundleIdentifier ?? "vorssaint", category: "VoiceTyping")
    static let listeningChanged = Notification.Name("VoiceTypingListeningChanged")
    /// Silence that ends an utterance. Shorter types sooner but splits sentences at brief hesitations.
    static var pauseThatEndsUtterance: TimeInterval {
        min(max(UserDefaults.standard.double(forKey: DefaultsKey.voiceTypingPauseSeconds), 0.3), 1.5)
    }

    private(set) var isListening = false {
        didSet {
            guard oldValue != isListening else { return }
            NotificationCenter.default.post(name: Self.listeningChanged, object: self)
            updateIndicator()
        }
    }

    private var monitor: Any?
    // Global monitors never see keys pressed in this app's own windows, so a local one covers those.
    private var localMonitor: Any?
    private var tapDetector = CommandDoubleTapDetector(intervalMilliseconds: 400)
    private var commandPressedAt: TimeInterval?
    /// Hold to talk: whether the hold key is down, and whether this listening session belongs to it.
    private var holdDown = false
    private var holdSession = false
    private let pasteLastHotkey = QuickToolHotkey(id: 82)
    private let copyLastHotkey = QuickToolHotkey(id: 83)
    private let engine = AVAudioEngine()
    private var tapInstalled = false
    private var starting = false
    private var apps: [InstalledApp] = []
    // Bumped on every start and stop, so a late result or follow-up from an older session does nothing.
    private var listeningGeneration = 0
    // Finished utterances wait here and are typed one at a time, in order, while listening goes on.
    private var pending: [Heard] = []
    /// A recognized utterance and how long getting it took, for the timing log.
    private struct Heard {
        let text: String
        let audioSeconds: Double
        let transcribeMilliseconds: Int
    }
    /// The utterance being typed now, and the last one typed (for "scratch that").
    private var current: Heard?
    private var scratch = ScratchMemory()
    private var mouseMonitor: Any?
    private var working = false
    /// After a double-tap off: the microphone is off, but what was already said is still being typed.
    private var draining = false
    private var typing: Bool { isListening || draining }
    private var heardSpeech = false
    private var secureSeenInUtterance = false
    private var secureWatch: Timer?

    // The audio tap runs on its own thread; what it touches sits behind this lock.
    private let audioLock = NSLock()
    /// The session's voice detector (a `SpeechDetectorSession`).
    private var liveDetector: AnyObject?
    /// The audio since the last pause, kept in memory only and dropped once transcribed.
    private var recorded: [AVAudioPCMBuffer] = []
    private var recordedFrames: AVAudioFramePosition = 0
    private var recording = false
    /// shortcut: an utterance longer than 5 minutes keeps only its first 5; raise if people dictate longer.
    private static let maxRecordedSeconds = 300.0

    private var strings: VoiceTypingFeatureStrings { FeatureStrings.voiceTyping(L10n.shared.language) }

    private init() {
        pasteLastHotkey.onPress = { [weak self] in self?.pasteLast() }
        copyLastHotkey.onPress = {
            MainActor.assumeIsolated {
                if let text = VoiceHistoryStore.shared.latest { VoiceHistoryStore.shared.copy(text) }
            }
        }
        // A new input device (AirPods connecting) stops the engine silently; stop listening with it.
        NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine,
                                               queue: .main) { [weak self] _ in
            Self.log.notice("audio configuration changed; stopping")
            self?.stopListening()
        }
    }

    func syncWithPreferences() {
        let defaults = UserDefaults.standard
        guard AppFeature.voiceTyping.isAvailable, defaults.bool(forKey: DefaultsKey.voiceTypingEnabled) else {
            MainActor.assumeIsolated { ParakeetEngine.shared.unload() }
            pasteLastHotkey.unregister()
            copyLastHotkey.unregister()
            if let monitor { NSEvent.removeMonitor(monitor) }
            if let localMonitor { NSEvent.removeMonitor(localMonitor) }
            if let mouseMonitor { NSEvent.removeMonitor(mouseMonitor) }
            monitor = nil
            localMonitor = nil
            mouseMonitor = nil
            stopListening()
            return
        }
        MainActor.assumeIsolated { ParakeetEngine.shared.load() }
        NotchService.shared.stopVoiceTyping = { [weak self] in self?.stopFromNotch() ?? false }
        _ = pasteLastHotkey.sync(enabled: defaults.bool(forKey: DefaultsKey.voiceTypingPasteLastEnabled),
                                 shortcut: GlobalShortcutRole.voiceTypingPasteLast.savedShortcut,
                                 storageKey: DefaultsKey.voiceTypingPasteLastShortcut)
        _ = copyLastHotkey.sync(enabled: defaults.bool(forKey: DefaultsKey.voiceTypingCopyLastEnabled),
                                shortcut: GlobalShortcutRole.voiceTypingCopyLast.savedShortcut,
                                storageKey: DefaultsKey.voiceTypingCopyLastShortcut)
        tapDetector = CommandDoubleTapDetector(
            intervalMilliseconds: defaults.double(forKey: DefaultsKey.voiceTypingDoubleTapIntervalMs))
        if monitor == nil {
            monitor = NSEvent.addGlobalMonitorForEvents(matching: [.flagsChanged, .keyDown]) { [weak self] in
                self?.handleKey($0)
            }
            localMonitor = NSEvent.addLocalMonitorForEvents(matching: [.flagsChanged, .keyDown]) { [weak self] event in
                self?.handleKey(event)
                return event
            }
            // A click can move the cursor, so "scratch that" forgets what it typed.
            mouseMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
                self?.scratch.userInput(duringOurInsert: false)
            }
        }
    }

    private func handleKey(_ event: NSEvent) {
        let defaults = UserDefaults.standard
        guard event.type == .flagsChanged else {
            // A key of the person's own: "scratch that" must not delete past it. Our own keystrokes arrive while working, or carry our process id.
            // Events reach the monitor late, so our own are also known by the process that posted them.
            let postedByUs = event.cgEvent?.getIntegerValueField(.eventSourceUnixProcessID)
                == Int64(ProcessInfo.processInfo.processIdentifier)
            scratch.userInput(duringOurInsert: working || postedByUs)
            if isListening, event.keyCode == UInt16(kVK_Escape),
               defaults.bool(forKey: DefaultsKey.voiceTypingEscapeCancels) {
                return stopListening()  // Esc throws away what is being said
            }
            // A key pressed while the hold key is down makes it a shortcut (Fn+arrow), not dictation.
            if holdSession { holdSession = false; stopListening() }
            return tapDetector.keyPressed()
        }
        // Hold to talk: press starts listening, release types what was said.
        let held = VoiceHoldKey.stored(defaults.string(forKey: DefaultsKey.voiceTypingHoldKey))
            .isDown(rawFlags: event.modifierFlags.rawValue)
        if held != holdDown {
            holdDown = held
            if held, !isListening {
                holdSession = true
                startListening()
            } else if !held, holdSession {
                holdSession = false
                stopAfterTyping()
            }
        }
        let toggleKey = VoiceToggleKey.stored(defaults.string(forKey: DefaultsKey.voiceTypingToggleKey))
        guard toggleKey != .off else { return }
        let (commandDown, otherModifiers) = toggleKey.split(event.modifierFlags.intersection(.deviceIndependentFlagsMask))
        let others = otherModifiers
        if commandDown, commandPressedAt == nil {
            commandPressedAt = event.timestamp
        } else if !commandDown, let pressedAt = commandPressedAt {
            commandPressedAt = nil
            // ⌘Tab and ⌘Space never reach an app's key monitor; the hardware key state still records them.
            let sinceKey = CGEventSource.secondsSinceLastEventType(.hidSystemState, eventType: .keyDown)
            if CommandDoubleTapDetector.keyWentDownDuringPress(
                secondsSinceLastKeyDown: sinceKey,
                secondsSincePress: ProcessInfo.processInfo.systemUptime - pressedAt) {
                tapDetector.keyPressed()
            }
        }
        let nanoseconds = UInt64(max(event.timestamp, 0) * 1_000_000_000)
        if tapDetector.flagsChanged(commandDown: commandDown, otherModifiersDown: others, timestamp: nanoseconds) {
            isListening ? stopAfterTyping() : startListening()
        }
    }

    // MARK: Listening

    private func startListening() {
        guard !starting else { return }
        #if canImport(FluidAudio)
        let (model, detector): (ParakeetEngine.State, VadManager?) = MainActor.assumeIsolated {
            (ParakeetEngine.shared.state, ParakeetEngine.shared.detector)
        }
        guard model == .ready, let detector else {
            // Parakeet is the only recognizer, so it has to be downloaded and loaded first.
            return notify(model == .downloaded || model == .loading ? strings.preparingModel : strings.downloadFirst)
        }
        starting = true
        authorizeMicrophone { [weak self] granted in
            guard let self else { return }
            self.starting = false
            // Turned off while the permission prompt was up.
            guard self.monitor != nil, !self.isListening else { return }
            guard granted else { return self.turnOff(because: self.strings.permissionDenied) }
            do {
                try self.startEngine()
            } catch {
                Self.log.error("audio engine failed: \(error.localizedDescription, privacy: .public)")
                return self.turnOff(because: self.strings.permissionDenied)
            }
            // A new session abandons anything the previous one was still typing.
            self.pending.removeAll()
            self.scratch.forget()
            self.working = false
            self.draining = false
            self.listeningGeneration += 1
            self.isListening = true
            self.startDetector(detector)
            // The hold key was let go while listening was still starting.
            if self.holdSession, !self.holdDown { self.holdSession = false; self.stopAfterTyping() }
            DispatchQueue.global(qos: .userInitiated).async {
                let apps = Self.installedApps()
                DispatchQueue.main.async { self.apps = apps }
            }
        }
        #else
        notify(strings.downloadFirst)
        #endif
    }

    /// A click on the island's Voice Typing notice: while listening it stops, like a double-tap,
    /// and what was already said is still typed. Returns false when there was nothing to stop.
    func stopFromNotch() -> Bool {
        guard isListening else { return false }
        stopAfterTyping()
        return true
    }

    private func pasteLast() {
        guard let text = MainActor.assumeIsolated({ VoiceHistoryStore.shared.latest }),
              !IsSecureEventInputEnabled() else { return }
        TransientPaste.shared.paste(text + " ")
    }

    private func authorizeMicrophone(_ done: @escaping (Bool) -> Void) {
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized: done(true)
        case .notDetermined: Permissions.shared.requestMicrophone { done($0) }
        default: done(false)
        }
    }

    private func startEngine() throws {
        let input = engine.inputNode
        useChosenMicrophone(on: input)
        let format = input.outputFormat(forBus: 0)
        guard format.channelCount > 0, format.sampleRate > 0 else {
            throw NSError(domain: "VoiceTyping", code: 1)  // no microphone
        }
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak self] buffer, _ in
            guard let self else { return }
            self.audioLock.lock()
            defer { self.audioLock.unlock() }
            #if canImport(FluidAudio)
            (self.liveDetector as? SpeechDetectorSession)?.append(buffer)
            #endif
            if self.recording,
               Double(self.recordedFrames) < Self.maxRecordedSeconds * buffer.format.sampleRate,
               let copy = Self.copy(buffer) {
                self.recorded.append(copy)
                self.recordedFrames += AVAudioFramePosition(buffer.frameLength)
            }
        }
        tapInstalled = true
        engine.prepare()
        do {
            try engine.start()
        } catch {
            input.removeTap(onBus: 0)
            tapInstalled = false
            throw error
        }
    }

    /// Points Voice Typing's audio engine at the microphone chosen in Settings, without changing
    /// the Mac's own input. An unplugged choice, or none, uses the Mac's current input.
    private func useChosenMicrophone(on input: AVAudioInputNode) {
        guard let unit = input.audioUnit else { return }
        let uid = UserDefaults.standard.string(forKey: DefaultsKey.voiceTypingMicrophoneUID) ?? ""
        var device = Self.audioDevice(uid: uid) ?? Self.defaultInputDevice()
        guard device != 0 else { return }
        AudioUnitSetProperty(unit, kAudioOutputUnitProperty_CurrentDevice, kAudioUnitScope_Global, 0,
                             &device, UInt32(MemoryLayout<AudioDeviceID>.size))
    }

    private static func audioDevice(uid: String) -> AudioDeviceID? {
        guard !uid.isEmpty else { return nil }
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyTranslateUIDToDevice,
                                                 mScope: kAudioObjectPropertyScopeGlobal,
                                                 mElement: kAudioObjectPropertyElementMain)
        var cfUID = uid as CFString
        var device = AudioDeviceID(0)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        let status = withUnsafeMutablePointer(to: &cfUID) { qualifier in
            AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address,
                                       UInt32(MemoryLayout<CFString>.size), qualifier, &size, &device)
        }
        return status == noErr && device != 0 ? device : nil
    }

    private static func defaultInputDevice() -> AudioDeviceID {
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultInputDevice,
                                                 mScope: kAudioObjectPropertyScopeGlobal,
                                                 mElement: kAudioObjectPropertyElementMain)
        var device = AudioDeviceID(0)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &device)
        return device
    }

    // MARK: Voice detector and Parakeet

    #if canImport(FluidAudio)
    private func startDetector(_ detector: VadManager) {
        let session = SpeechDetectorSession(detector: detector, silence: Self.pauseThatEndsUtterance) { [weak self] speaking in
            self?.detectorHeard(speaking: speaking)
        }
        audioLock.lock()
        liveDetector = session
        recorded = []
        recordedFrames = 0
        recording = true
        audioLock.unlock()
        heardSpeech = false
        secureSeenInUtterance = IsSecureEventInputEnabled()
        // Secure input at any moment of an utterance (a password field) discards all of it.
        secureWatch = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
            if IsSecureEventInputEnabled() { self?.secureSeenInUtterance = true }
        }
    }
    #endif

    @MainActor private func detectorHeard(speaking: Bool) {
        guard liveDetector != nil else { return }
        if speaking {
            // Keep a moment before the detector noticed speech, so the first word is whole.
            trimSegment(keepingSeconds: 0.5)
            heardSpeech = true
        } else if heardSpeech {
            heardSpeech = false
            transcribeUtterance()
        }
    }

    /// Parakeet reads the utterance's audio; the result joins the typing queue.
    private func transcribeUtterance() {
        let segment = takeSegment()
        let secure = secureSeenInUtterance || IsSecureEventInputEnabled()
        secureSeenInUtterance = IsSecureEventInputEnabled()
        let generation = listeningGeneration
        let audioSeconds = segment.reduce(0) { $0 + Double($1.frameLength) / $1.format.sampleRate }
        Task { @MainActor [weak self] in
            let started = ContinuousClock.now
            let text = await ParakeetEngine.shared.transcribe(segment)
            let took = started.duration(to: .now)
            guard let self, generation == self.listeningGeneration else { return }
            if !secure, let text, !text.isEmpty {
                self.pending.append(Heard(text: text, audioSeconds: audioSeconds,
                                          transcribeMilliseconds: Int(took.components.seconds * 1000
                                                                      + took.components.attoseconds / 1_000_000_000_000_000)))
            }
            self.processNext()
        }
    }

    private func processNext() {
        guard !working, typing, !pending.isEmpty else {
            if !working, pending.isEmpty { draining = false }
            return
        }
        working = true
        let heard = pending.removeFirst()
        current = heard
        let utterance = heard.text
        let generation = listeningGeneration
        let typeNext: () -> Void = { [weak self] in
            guard let self, generation == self.listeningGeneration else { return }
            self.working = false
            self.processNext()
        }
        let defaults = UserDefaults.standard
        let fixes = VoiceReplacement.decode(defaults.string(forKey: DefaultsKey.voiceTypingReplacements))
        let text = VoiceTypingSupport.applying(fixes, to: utterance)
        let commands = defaults.bool(forKey: DefaultsKey.voiceTypingCommandsEnabled)
        run(VoiceTypingSupport.actions(for: text, commands: commands)[...], then: typeNext)
    }

    /// Double-tap off, like Wispr Flow: the microphone stops now, and the utterance
    /// in progress is still typed.
    private func stopAfterTyping() {
        guard isListening else { return }
        let spoke = heardSpeech
        heardSpeech = false
        draining = true
        if spoke {
            transcribeUtterance()
        } else {
            _ = takeSegment()
        }
        stopMicrophone()
        processNext()
    }

    /// Stops everything now, dropping anything not yet typed.
    private func stopListening() {
        if isListening { Self.log.notice("stop listening") }
        listeningGeneration += 1
        pending.removeAll()
        working = false
        draining = false
        stopMicrophone()
    }

    private func stopMicrophone() {
        secureWatch?.invalidate()
        secureWatch = nil
        audioLock.lock()
        let detector = liveDetector
        liveDetector = nil
        recording = false
        recorded = []
        recordedFrames = 0
        audioLock.unlock()
        #if canImport(FluidAudio)
        (detector as? SpeechDetectorSession)?.stop()
        #endif
        if engine.isRunning { engine.stop() }
        if tapInstalled {
            engine.inputNode.removeTap(onBus: 0)
            tapInstalled = false
        }
        isListening = false
    }

    // MARK: Recorded audio

    private func trimSegment(keepingSeconds seconds: Double) {
        audioLock.lock()
        defer { audioLock.unlock() }
        while let first = recorded.first,
              Double(recordedFrames - AVAudioFramePosition(first.frameLength)) >= seconds * first.format.sampleRate {
            recorded.removeFirst()
            recordedFrames -= AVAudioFramePosition(first.frameLength)
        }
    }

    /// The audio since the last pause; recording goes on.
    private func takeSegment() -> [AVAudioPCMBuffer] {
        audioLock.lock()
        defer { audioLock.unlock() }
        let buffers = recorded
        recorded = []
        recordedFrames = 0
        return buffers
    }

    /// The tap reuses its buffers, so a kept one is copied.
    private static func copy(_ buffer: AVAudioPCMBuffer) -> AVAudioPCMBuffer? {
        guard let source = buffer.floatChannelData,
              let copy = AVAudioPCMBuffer(pcmFormat: buffer.format, frameCapacity: buffer.frameLength),
              let target = copy.floatChannelData else { return nil }
        copy.frameLength = buffer.frameLength
        for channel in 0..<Int(buffer.format.channelCount) {
            target[channel].update(from: source[channel], count: Int(buffer.frameLength))
        }
        return copy
    }

    // MARK: Notices

    private func turnOff(because message: String) {
        UserDefaults.standard.set(false, forKey: DefaultsKey.voiceTypingEnabled)
        syncWithPreferences()
        notify(message)
    }

    /// Shows the message in the island, then puts the listening state back.
    /// Without the island (or once the feature is off) it becomes a notification.
    private func notify(_ message: String) {
        guard NotchService.shared.showVoiceTyping(detail: message) else {
            return Notifier.post(title: strings.title, body: message)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { [weak self] in self?.updateIndicator() }
    }

    /// A command's result, in the island only: without it a result is not worth a notification.
    private func showResult(_ message: String) {
        guard NotchService.shared.showVoiceTyping(detail: message) else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { [weak self] in self?.updateIndicator() }
    }

    private func updateIndicator() {
        if isListening {
            NotchService.shared.showVoiceTyping(detail: strings.listening)
        } else {
            NotchService.shared.retractVoiceTypingNotice()
        }
    }

    // MARK: Actions

    /// Runs actions in order. A keyboard action under secure input, or a failed
    /// insert, drops the rest, so Return never follows text that did not land.
    private func run(_ actions: ArraySlice<VoiceAction>, then done: @escaping () -> Void) {
        guard typing, let action = actions.first else { return done() }
        let next: () -> Void = { [weak self] in self?.run(actions.dropFirst(), then: done) }
        switch action {
        case .type, .pressReturn, .newLine, .scratch:
            guard !IsSecureEventInputEnabled() else { return done() }
        case .openApp, .stopListening:
            break
        }
        switch action {
        case .type(let text):
            var settled = false
            // Pasting is faster for long text; the clipboard is put back afterwards.
            let pasteSetting = UserDefaults.standard.bool(forKey: DefaultsKey.voiceTypingPasteText)
            let pastes = VoiceTypingSupport.pastes(text, pasteSetting: pasteSetting)
            let insertStarted = ContinuousClock.now
            let heard = current
            let logTiming = {
                guard let heard else { return }
                let insert = insertStarted.duration(to: .now)
                let insertMs = Int(insert.components.seconds * 1000 + insert.components.attoseconds / 1_000_000_000_000_000)
                Self.log.info("""
                    utterance pause=\(Self.pauseThatEndsUtterance, format: .fixed(precision: 2), privacy: .public)s \
                    audio=\(heard.audioSeconds, format: .fixed(precision: 1), privacy: .public)s \
                    transcribe=\(heard.transcribeMilliseconds, privacy: .public)ms insert=\(insertMs, privacy: .public)ms \
                    chars=\(text.count, privacy: .public) mode=\(pastes ? "pasted" : "typed", privacy: .public)
                    """)
            }
            let advance = {
                DispatchQueue.main.async {
                    guard !settled else { return }
                    settled = true
                    self.scratch.landed()
                    logTiming()
                    next()
                }
            }
            let typeIt = {
                TextSnippetService.postExpansion(deleteCount: 0, typedTrigger: "", text: text + " ",
                                                 trailingKeyCode: nil, trailingFlags: [], didExpand: advance)
            }
            // A failed paste is never scratchable. Long text that was only pasted for speed is typed instead.
            let pasteFailed = {
                DispatchQueue.main.async {
                    guard !settled else { return }
                    if !pasteSetting, self.typing, typeIt() { return }
                    self.scratch.failed()
                    settled = true
                    done()
                }
            }
            scratch.inserting(TypedUtterance(text: text, appPID: NSWorkspace.shared.frontmostApplication?.processIdentifier ?? 0))
            let posted = pastes ? TransientPaste.shared.paste(text + " ", didPostShortcut: advance, didFail: pasteFailed) : typeIt()
            guard posted else { scratch.failed(); return done() }
            MainActor.assumeIsolated { VoiceHistoryStore.shared.add(text) }
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                guard !settled else { return }
                settled = true
                self.scratch.failed()  // not confirmed in time: never scratchable
                done()
            }
        case .pressReturn:
            postKey(CGKeyCode(kVK_Return), flags: [])
            scratch.forget()  // once sent, there is nothing left to scratch
            showResult(strings.sent)
            next()
        case .newLine:
            postKey(CGKeyCode(kVK_Return), flags: .maskShift)
            scratch.forget()
            showResult(strings.newLineDone)
            next()
        case .scratch:
            let frontmost = NSWorkspace.shared.frontmostApplication?.processIdentifier
            if let count = scratch.takeDeleteCount(frontmostPID: frontmost) {
                for _ in 0..<count { postKey(CGKeyCode(kVK_Delete), flags: []) }
                showResult(strings.scratched)
            } else {
                showResult(strings.nothingToScratch)
            }
            next()
        case .openApp(let name):
            if let app = AppNameMatcher.bestMatch(for: name, in: apps) {
                NSWorkspace.shared.openApplication(at: app.url, configuration: NSWorkspace.OpenConfiguration())
                scratch.forget()
                showResult(String(format: strings.openedFormat, app.name))
            } else {
                notify(String(format: strings.noAppFormat, name))
            }
            next()
        case .stopListening:
            stopListening()
            done()
        }
    }

    private func postKey(_ keyCode: CGKeyCode, flags: CGEventFlags) {
        let source = CGEventSource(stateID: .hidSystemState)
        for down in [true, false] {
            let event = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: down)
            event?.flags = flags
            event?.post(tap: .cghidEventTap)
        }
    }

    private static func installedApps() -> [InstalledApp] {
        InstalledApps.installedApplications(includeSystemApplications: true).map { app in
            let used = try? app.url.resourceValues(forKeys: [.contentAccessDateKey]).contentAccessDate
            return InstalledApp(name: app.name, url: app.url, lastUsed: used)
        }
    }
}
