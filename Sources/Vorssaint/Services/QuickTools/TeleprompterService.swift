// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import AVFoundation
import Carbon.HIToolbox
import Speech
import SwiftUI

/// Shows a script in a panel under the camera, or in a window the reader
/// drags anywhere, and moves it at a steady pace, while the reader is heard,
/// or word by word with on-device speech recognition. The microphone and the
/// recognizer run only while a listening mode plays; nothing runs while the
/// panel is closed.
final class TeleprompterService: ObservableObject {
    static let shared = TeleprompterService()

    @Published private(set) var isVisible = false
    @Published private(set) var isPlaying = false
    @Published private(set) var countdown: Int?
    @Published private(set) var pages: [String] = []
    @Published private(set) var pageIndex = 0
    /// The next word to read on the page while following speech.
    @Published private(set) var trackedWord = 0
    @Published private(set) var isSpeaking = false
    /// The mode playing now, after any fallback a missing permission forced.
    @Published private(set) var activeMode = TeleprompterMode.classic
    @Published private(set) var notice: String?
    /// Moves on every return to the top of the page.
    @Published private(set) var rewind = 0
    @Published private(set) var shortcutRegistrationFailed = false

    private(set) var words: [TeleprompterWord] = []
    private var tracker = TeleprompterTracker(keys: [])
    private let hotkey = QuickToolHotkey(id: 25)
    private var panel: NSPanel?
    private var keyMonitor: Any?
    private var defaultsObserver: NSObjectProtocol?
    private var countdownTimer: Timer?
    private var floatingOrigin: CGPoint?
    private var script = ""
    private var placement = TeleprompterPlacement.notch
    /// Bumped whenever listening stops, so late callbacks from an old
    /// request or permission prompt do nothing.
    private var generation = 0
    private var audioEngine: AVAudioEngine?
    private var sink: TeleprompterAudioSink?
    private var recognizer: SFSpeechRecognizer?
    private var recognitionTask: SFSpeechRecognitionTask?
    private var failedRequests = 0

    private init() {
        hotkey.onPress = { [weak self] in self?.toggle() }
    }

    private var defaults: UserDefaults { .standard }

    func syncWithPreferences() {
        let available = AppFeature.teleprompter.isAvailable
        let shortcut = GlobalShortcut.saved(for: DefaultsKey.teleprompterShortcut, fallback: .teleprompterDefault)
        shortcutRegistrationFailed = !hotkey.sync(
            enabled: available && defaults.bool(forKey: DefaultsKey.teleprompterShortcutEnabled),
            shortcut: shortcut, storageKey: DefaultsKey.teleprompterShortcut)
        if !available { hide() }
    }

    func suspend() {
        hotkey.unregister()
        hide()
    }

    func toggle() {
        if isVisible { hide() } else { show() }
    }

    func show() {
        guard AppFeature.teleprompter.isAvailable, SessionActivity.shared.isActive else { return }
        if isVisible {
            panel?.orderFrontRegardless()
            return
        }
        script = defaults.string(forKey: DefaultsKey.teleprompterScript) ?? ""
        pages = TeleprompterSupport.pages(from: script)
        notice = nil
        load(page: 0)
        let panel = ensurePanel()
        isVisible = true
        applyWindowPreferences(reposition: true)
        panel.alphaValue = 0
        panel.orderFrontRegardless()
        panel.makeKey()
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.15
            panel.animator().alphaValue = 1
        }
        installMonitors(for: panel)
        play()
    }

    func hide() {
        stopPlaying()
        removeMonitors()
        if let panel, panel.isVisible {
            if placement == .floating { floatingOrigin = panel.frame.origin }
            panel.orderOut(nil)
        }
        isVisible = false
    }

    // MARK: - Playback

    func togglePlay() {
        if isPlaying || countdown != nil { stopPlaying() } else { play() }
    }

    /// Starts after the chosen countdown, from wherever the page rests.
    func play() {
        guard isVisible, !pages.isEmpty, !isPlaying, countdown == nil else { return }
        if tracker.isFinished, pageIndex == pages.count - 1 { restart() }
        let seconds = TeleprompterSupport.sanitizedCountdown(defaults.integer(forKey: DefaultsKey.teleprompterCountdown))
        guard seconds > 0 else { beginPlaying(); return }
        countdown = seconds
        countdownTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] timer in
            guard let self, let remaining = self.countdown else { timer.invalidate(); return }
            if remaining > 1 {
                self.countdown = remaining - 1
            } else {
                timer.invalidate()
                self.countdownTimer = nil
                self.countdown = nil
                self.beginPlaying()
            }
        }
    }

    func restart() {
        let wasPlaying = isPlaying
        stopPlaying()
        load(page: 0)
        if wasPlaying { play() }
    }

    func nextPage() { turn(to: pageIndex + 1) }
    func previousPage() { turn(to: pageIndex - 1) }

    /// The steady modes call this when the text has run out.
    func reachedEnd() {
        guard isPlaying else { return }
        if pageIndex < pages.count - 1 { turn(to: pageIndex + 1) } else { stopPlaying() }
    }

    private func turn(to page: Int) {
        guard pages.indices.contains(page), page != pageIndex else { return }
        let wasPlaying = isPlaying
        stopPlaying()
        load(page: page)
        if wasPlaying { beginPlaying() }
    }

    private func load(page: Int) {
        pageIndex = pages.indices.contains(page) ? page : 0
        words = pages.isEmpty ? [] : TeleprompterSupport.words(in: pages[pageIndex])
        tracker = TeleprompterTracker(keys: words.map(\.key))
        trackedWord = 0
        rewind += 1
    }

    private func stopPlaying() {
        countdownTimer?.invalidate()
        countdownTimer = nil
        countdown = nil
        isPlaying = false
        stopListening()
    }

    /// Settles which mode can actually run, asking for what it needs, then
    /// plays. A refused permission falls back to a mode that needs less and
    /// says why, so the reader is never left with a still page.
    private func beginPlaying() {
        guard isVisible, !pages.isEmpty else { return }
        let wanted = TeleprompterMode.sanitized(defaults.string(forKey: DefaultsKey.teleprompterMode))
        let request = generation
        resolve(wanted) { [weak self] mode, reason in
            guard let self, request == self.generation, self.isVisible else { return }
            if let reason { self.notice = reason }
            self.activeMode = mode
            self.isPlaying = true
            if mode.needsMicrophone, !self.startListening(mode) {
                self.activeMode = .classic
                self.notice = self.strings.microphoneDenied
            }
        }
    }

    private var strings: TeleprompterStrings { FeatureStrings.teleprompter(L10n.shared.language) }

    private func resolve(_ mode: TeleprompterMode, _ done: @escaping (TeleprompterMode, String?) -> Void) {
        guard mode.needsMicrophone else { return done(.classic, nil) }
        withMicrophone { [weak self] granted in
            guard let self else { return }
            guard granted else { return done(.classic, self.strings.microphoneDenied) }
            guard mode.needsSpeechRecognition else { return done(mode, nil) }
            let identifier = self.defaults.string(forKey: DefaultsKey.teleprompterSpeechLocale) ?? ""
            let recognizer = identifier.isEmpty ? SFSpeechRecognizer() : SFSpeechRecognizer(locale: Locale(identifier: identifier))
            // Recognition stays on this Mac: a language it cannot handle
            // here scrolls with the voice instead of sending audio away.
            guard let recognizer, recognizer.supportsOnDeviceRecognition else {
                return done(.voice, self.strings.onDeviceUnavailable)
            }
            self.withSpeechRecognition { granted in
                guard granted else { return done(.voice, self.strings.speechDenied) }
                self.recognizer = recognizer
                done(.tracking, nil)
            }
        }
    }

    private func withMicrophone(_ done: @escaping (Bool) -> Void) {
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized: done(true)
        case .notDetermined: Permissions.shared.requestMicrophone(completion: done)
        default: done(false)
        }
    }

    private func withSpeechRecognition(_ done: @escaping (Bool) -> Void) {
        switch SFSpeechRecognizer.authorizationStatus() {
        case .authorized: done(true)
        case .notDetermined:
            SFSpeechRecognizer.requestAuthorization { status in
                DispatchQueue.main.async {
                    Permissions.shared.refresh()
                    done(status == .authorized)
                }
            }
        default: done(false)
        }
    }

    // MARK: - Listening

    private func startListening(_ mode: TeleprompterMode) -> Bool {
        stopListening()
        let engine = AVAudioEngine()
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else { return false }
        let sink = TeleprompterAudioSink()
        let listening = generation
        sink.onSpeakingChange = { [weak self] speaking in
            DispatchQueue.main.async {
                guard let self, listening == self.generation else { return }
                self.isSpeaking = speaking
            }
        }
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in sink.receive(buffer) }
        engine.prepare()
        do { try engine.start() } catch {
            input.removeTap(onBus: 0)
            return false
        }
        audioEngine = engine
        self.sink = sink
        failedRequests = 0
        if mode == .tracking { beginRecognitionRequest() }
        return true
    }

    private func beginRecognitionRequest() {
        guard let recognizer, let sink else { return }
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        request.requiresOnDeviceRecognition = true
        request.addsPunctuation = false
        request.taskHint = .dictation
        // Words of the page help the recognizer with names and jargon.
        request.contextualStrings = Array(Set(pages[pageIndex].split(whereSeparator: { $0.isWhitespace })
            .map(String.init).filter { $0.count > 3 })).prefix(100).map { $0 }
        sink.setRequest(request)
        tracker.beginRequest()
        let listening = generation
        recognitionTask = recognizer.recognitionTask(with: request) { [weak self] result, error in
            let transcript = result?.bestTranscription.formattedString
            let ended = error != nil || result?.isFinal == true
            DispatchQueue.main.async {
                guard let self, listening == self.generation else { return }
                if let transcript { self.heard(transcript) }
                if ended { self.requestEnded(withResult: transcript != nil) }
            }
        }
    }

    private func heard(_ transcript: String) {
        failedRequests = 0
        guard tracker.update(transcript: transcript) else { return }
        trackedWord = tracker.position
        if tracker.isFinished {
            // Let the last word be seen read before the page turns.
            let page = pageIndex
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in
                guard let self, self.isPlaying, self.pageIndex == page else { return }
                if page < self.pages.count - 1 { self.turn(to: page + 1) } else { self.stopPlaying() }
            }
        }
    }

    /// A request ends on a long silence or an error; listening goes on with
    /// a fresh one. Requests that keep failing without a word mean the
    /// recognizer cannot run here, so the page follows the voice instead.
    private func requestEnded(withResult: Bool) {
        guard isPlaying, activeMode == .tracking else { return }
        failedRequests = withResult ? 0 : failedRequests + 1
        recognitionTask = nil
        if failedRequests >= 3 {
            sink?.setRequest(nil)
            activeMode = .voice
            notice = strings.onDeviceUnavailable
            return
        }
        beginRecognitionRequest()
    }

    private func stopListening() {
        generation += 1
        sink?.setRequest(nil)
        recognitionTask?.cancel()
        recognitionTask = nil
        if let audioEngine {
            audioEngine.inputNode.removeTap(onBus: 0)
            audioEngine.stop()
        }
        audioEngine = nil
        sink = nil
        isSpeaking = false
    }

    // MARK: - Panel

    /// Borderless panels refuse key status by default; the teleprompter
    /// takes the keyboard so Space, the arrows and Esc work at once.
    private final class KeyablePanel: OverlayPanel {
        override var canBecomeKey: Bool { true }
    }

    private func ensurePanel() -> NSPanel {
        if let panel { return panel }
        let panel = KeyablePanel(contentRect: NSRect(x: 0, y: 0, width: TeleprompterSupport.defaultWidth,
                                                     height: TeleprompterSupport.defaultHeight),
                                 styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.title = FeatureStrings.teleprompter(L10n.shared.language).pageTitle
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.level = .floating
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        let host = NSHostingController(rootView: TeleprompterView())
        host.sizingOptions = []
        panel.contentViewController = host
        self.panel = panel
        return panel
    }

    private func applyWindowPreferences(reposition: Bool) {
        guard let panel else { return }
        let placement = TeleprompterPlacement.sanitized(defaults.string(forKey: DefaultsKey.teleprompterPlacement))
        if placement != self.placement, self.placement == .floating { floatingOrigin = panel.frame.origin }
        let moved = placement != self.placement
        self.placement = placement
        panel.isMovableByWindowBackground = placement == .floating
        panel.hasShadow = placement == .floating
        panel.sharingType = defaults.bool(forKey: DefaultsKey.teleprompterHideFromCapture) ? .none : .readOnly
        // Under the camera means the display that has one: the built-in
        // screen with the notch, else the one with the pointer.
        let screen = NSScreen.screens.first { $0.safeAreaInsets.top > 0 } ?? NSScreen.withMouse ?? NSScreen.screens.first
        let screenFrame = screen?.frame ?? CGRect(x: 0, y: 0, width: 1440, height: 900)
        let top = min(screen?.visibleFrame.maxY ?? screenFrame.maxY, screenFrame.maxY - (screen?.safeAreaInsets.top ?? 0))
        var frame = TeleprompterSupport.frame(width: defaults.double(forKey: DefaultsKey.teleprompterWidth),
                                              height: defaults.double(forKey: DefaultsKey.teleprompterHeight),
                                              screen: screenFrame, top: top)
        if placement == .floating {
            if !reposition && !moved {
                frame.origin = CGPoint(x: panel.frame.minX, y: panel.frame.maxY - frame.height)
            } else if let floatingOrigin, NSScreen.screens.contains(where: {
                $0.frame.contains(CGPoint(x: floatingOrigin.x + 1, y: floatingOrigin.y + 1))
            }) {
                frame.origin = floatingOrigin
            }
        }
        panel.setFrame(frame, display: true, animate: false)
    }

    // MARK: - Monitors

    private func installMonitors(for panel: NSPanel) {
        removeMonitors()
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self, weak panel] event in
            guard let self, let panel, event.window === panel else { return event }
            switch Int(event.keyCode) {
            case kVK_Escape: self.hide()
            case kVK_Space: self.togglePlay()
            case kVK_LeftArrow: self.previousPage()
            case kVK_RightArrow: self.nextPage()
            default: return event
            }
            return nil
        }
        // Settings edits reach an open teleprompter; nothing listens while it is closed.
        defaultsObserver = DefaultsChangeObserver.observe { [weak self] in self?.preferencesChanged() }
    }

    private func removeMonitors() {
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        keyMonitor = nil
        if let defaultsObserver { NotificationCenter.default.removeObserver(defaultsObserver) }
        defaultsObserver = nil
    }

    private func preferencesChanged() {
        guard isVisible else { return }
        guard AppFeature.teleprompter.isAvailable else { return hide() }
        applyWindowPreferences(reposition: false)
        let current = defaults.string(forKey: DefaultsKey.teleprompterScript) ?? ""
        if current != script {
            script = current
            stopPlaying()
            pages = TeleprompterSupport.pages(from: script)
            load(page: min(pageIndex, max(0, pages.count - 1)))
        }
    }
}

/// Receives microphone buffers on the audio thread: feeds the recognition
/// request, when there is one, and reports when the voice starts or stops.
final class TeleprompterAudioSink {
    private let lock = NSLock()
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var gate = TeleprompterVoiceGate()
    var onSpeakingChange: ((Bool) -> Void)?

    func setRequest(_ request: SFSpeechAudioBufferRecognitionRequest?) {
        lock.lock()
        let previous = self.request
        self.request = request
        lock.unlock()
        previous?.endAudio()
    }

    func receive(_ buffer: AVAudioPCMBuffer) {
        let level = buffer.floatChannelData.map {
            TeleprompterVoiceGate.decibels(UnsafeBufferPointer(start: $0[0], count: Int(buffer.frameLength)))
        } ?? -.infinity
        lock.lock()
        request?.append(buffer)
        let was = gate.isSpeaking
        let now = gate.update(decibels: level, at: ProcessInfo.processInfo.systemUptime)
        lock.unlock()
        if now != was { onSpeakingChange?(now) }
    }
}
