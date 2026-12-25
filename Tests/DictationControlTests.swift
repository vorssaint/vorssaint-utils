// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Combine
import Foundation

enum DictationControlTests {
    private static func scrollContainment(_ suite: TestSuite) {
        func blocks(_ deltaY: CGFloat, minY: CGFloat, doc: CGFloat = 1000, flipped: Bool = true, deltaX: CGFloat = 0) -> Bool {
            ScrollContainment.blocks(deltaX: deltaX, deltaY: deltaY, visibleMinY: minY, visibleHeight: 400,
                                     documentHeight: doc, flipped: flipped)
        }
        suite.expect(blocks(5, minY: 0) && blocks(-5, minY: 600) && !blocks(5, minY: 300) && !blocks(-5, minY: 0),
                     "a scrolling model list stops the wheel at its top and bottom instead of scrolling the page")
        suite.expect(blocks(5, minY: 600, flipped: false) && blocks(-5, minY: 0, flipped: false)
                     && !blocks(-5, minY: 600, flipped: false),
                     "scroll containment reads the edges of unflipped content too")
        suite.expect(!blocks(5, minY: 0, doc: 400) && !blocks(1, minY: 0, deltaX: 8) && !blocks(0, minY: 0),
                     "a list that fits, sideways scrolling and empty events still reach the page")
    }

    static func run(_ suite: TestSuite) {
        triggerInterpreter(suite)
        scrollContainment(suite)
        MainActor.assumeIsolated { sessionPipeline(suite) }
        MainActor.assumeIsolated { liveTranscription(suite) }
        MainActor.assumeIsolated { vocabularyPipeline(suite) }
        hudAndStrings(suite)
        settingsSupport(suite)
        MainActor.assumeIsolated { settingsViewModel(suite) }
        testHelpersAndWAV(suite)
        MainActor.assumeIsolated { microphoneTester(suite) }
        MainActor.assumeIsolated { transcriptionTester(suite) }
    }

    // MARK: - Trigger interpreter

    private static func triggerInterpreter(_ suite: TestSuite) {
        var holdOnly = DictationTriggerInterpreter(activationMode: .holdOnly)
        suite.expect(holdOnly.handle(.keyDown(at: 0)) == .start(.hold) && holdOnly.handle(.keyUp(at: 1)) == .stop
                     && holdOnly.handle(.keyDown(at: 5)) == .start(.hold) && holdOnly.handle(.keyUp(at: 5.05)) == .cancel,
                     "holdOnly stops on hold and cancels accidental short tap")

        var tapOnly = DictationTriggerInterpreter(activationMode: .tapOnly)
        suite.expect(tapOnly.handle(.keyDown(at: 0)) == .start(.toggle)
                     && tapOnly.handle(.keyDown(at: 0.1)) == .none
                     && tapOnly.handle(.keyUp(at: 3)) == .none && tapOnly.handle(.keyDown(at: 4)) == .stop
                     && tapOnly.handle(.keyUp(at: 4.1)) == .none && !tapOnly.isRecording,
                     "tapOnly toggles regardless of hold length")

        var esc = DictationTriggerInterpreter(activationMode: .holdOnly)
        _ = esc.handle(.keyDown(at: 0))
        suite.expect(esc.handle(.escape) == .cancel && esc.handle(.keyUp(at: 0.5)) == .none
                     && esc.handle(.keyDown(at: 1), canStart: false) == .none,
                     "escape cancels and busy blocks new starts")

        var reset = DictationTriggerInterpreter(activationMode: .holdOnly)
        _ = reset.handle(.keyDown(at: 0))
        reset.reset()
        suite.expect(reset.isKeyDown && reset.handle(.keyUp(at: 1)) == .none, "reset preserves physical key state")
        _ = reset.handle(.keyDown(at: 2))
        reset.releaseKey()
        suite.expect(!reset.isKeyDown && reset.handle(.keyDown(at: 3)) == .start(.hold), "releaseKey clears key state")

        var chord = DictationTriggerInterpreter(activationMode: .holdOnly)
        suite.expect(chord.handle(.keyDown(at: 0)) == .start(.hold) && chord.handle(.interrupt) == .cancel
                     && !chord.isRecording && chord.handle(.keyUp(at: 1)) == .none,
                     "interrupt cancels a recording its own press started")
        var stopping = DictationTriggerInterpreter(activationMode: .tapOnly)
        _ = stopping.handle(.keyDown(at: 0)); _ = stopping.handle(.keyUp(at: 0.1))
        suite.expect(stopping.handle(.keyDown(at: 2)) == .stop && stopping.handle(.interrupt) == .none,
                     "interrupt leaves alone a press that only stopped a recording")

        modifierKeyTrigger(suite)
    }

    private static func modifierKeyTrigger(_ suite: TestSuite) {
        let rightCommand = Int64(54), rightOption = Int64(61)
        let rCmd: UInt64 = 0x100000 | 0x10, lCmd: UInt64 = 0x100000 | 0x08, rOpt: UInt64 = 0x80000 | 0x40
        let shift: UInt64 = 0x20000 | 0x02

        suite.expect(GlobalShortcut(storageValue: ":54")?.isModifierKeyTrigger == true
                     && GlobalShortcut(storageValue: ":55") == nil
                     && GlobalShortcut(keyCode: rightCommand, modifiers: [.command]).isModifierKeyTrigger == false
                     && GlobalShortcutRole.dictation.allowsModifierKeyTrigger
                     && !GlobalShortcutRole.keepAwake.allowsModifierKeyTrigger
                     && GlobalShortcutRole.dictation.assignedShortcut(storedValue: { _ in ":54" })?.isModifierKeyTrigger == true
                     && GlobalShortcutRole.keepAwake.assignedShortcut(storedValue: { _ in ":54" }) == GlobalShortcutRole.keepAwake.defaultShortcut,
                     "only right-hand modifiers on their own parse as a trigger and only dictation accepts them")

        var hold = DictationModifierHold(keyCode: rightCommand)
        suite.expect(hold.flagsChanged(flags: rCmd, at: 1) == [] && hold.armedAt == 1
                     && hold.soloDelayElapsed() == [.press(at: 1)]
                     && hold.flagsChanged(flags: 0, at: 3) == [.release(at: 3)],
                     "held alone presses after the delay and releases on key up")

        var tap = DictationModifierHold(keyCode: rightCommand)
        _ = tap.flagsChanged(flags: rCmd, at: 1)
        suite.expect(tap.flagsChanged(flags: 0, at: 1.1) == [.press(at: 1), .release(at: 1.1)]
                     && tap.soloDelayElapsed() == [],
                     "a quick tap presses and releases at once")

        var combo = DictationModifierHold(keyCode: rightCommand)
        _ = combo.flagsChanged(flags: rCmd, at: 1)
        suite.expect(combo.otherInput() == [] && combo.soloDelayElapsed() == []
                     && combo.flagsChanged(flags: 0, at: 1.3) == [],
                     "Right ⌘ 9 typed quickly never reaches dictation")

        var late = DictationModifierHold(keyCode: rightCommand)
        _ = late.flagsChanged(flags: rCmd, at: 1); _ = late.soloDelayElapsed()
        suite.expect(late.otherInput() == [.interrupt] && late.flagsChanged(flags: 0, at: 2) == [],
                     "a key after the delay interrupts and the release stays silent")

        var withShift = DictationModifierHold(keyCode: rightCommand)
        _ = withShift.flagsChanged(flags: rCmd, at: 1)
        suite.expect(withShift.flagsChanged(flags: rCmd | shift, at: 1.1) == []
                     && withShift.flagsChanged(flags: rCmd, at: 1.2) == [] && withShift.armedAt == nil
                     && withShift.flagsChanged(flags: 0, at: 1.3) == [],
                     "another modifier spoils the press until the trigger comes up")

        var otherSide = DictationModifierHold(keyCode: rightCommand)
        suite.expect(otherSide.flagsChanged(flags: lCmd, at: 1) == [] && otherSide.armedAt == nil
                     && otherSide.flagsChanged(flags: lCmd | 0x10, at: 1.1) == [] && otherSide.armedAt == nil,
                     "left ⌘ does not trigger and does not count as alone")

        var recording = ModifierKeyRecording()
        suite.expect(recording.flagsChanged(keyCode: rightOption, flags: rOpt) == nil
                     && recording.flagsChanged(keyCode: rightOption, flags: 0) == rightOption,
                     "recording captures a right-hand modifier pressed alone")
        recording = ModifierKeyRecording()
        _ = recording.flagsChanged(keyCode: rightCommand, flags: rCmd)
        recording.keyPressed()
        suite.expect(recording.flagsChanged(keyCode: rightCommand, flags: 0) == nil
                     && recording.flagsChanged(keyCode: 55, flags: lCmd) == nil
                     && recording.flagsChanged(keyCode: 55, flags: 0) == nil,
                     "a combination or a left-hand modifier records nothing")
    }

    // MARK: - Session doubles & harness

    private final class FakeRecorder: DictationAudioRecording {
        var audio: DictationAudio, startError: Error?
        var startCount = 0, stopCount = 0, cancelCount = 0
        var onLevel: (@Sendable (Float) -> Void)?, onEnded: (@Sendable () -> Void)?
        init(_ audio: DictationAudio) { self.audio = audio }
        func start(levelHandler: @escaping @Sendable (Float) -> Void,
                   endedHandler: @escaping @Sendable () -> Void) async throws {
            startCount += 1
            if let startError { throw startError }
            onLevel = levelHandler; onEnded = endedHandler
        }
        func stop() async throws -> DictationAudio { stopCount += 1; return audio }
        func cancel() { cancelCount += 1 }
        var onChunk: (@Sendable ([Float]) -> Void)?
        func setChunkHandler(_ handler: (@Sendable ([Float]) -> Void)?) { onChunk = handler }
    }

    private final class FakeEngine: DictationEngine {
        let kind: DictationEngineKind, modelID: String?
        var avail: DictationEngineAvailability = .available, knownAvail: DictationEngineAvailability?
        var prepareError: Error?, transcript: Result<String, Error> = .success("hello world")
        var holdsPrepare = false, holdsTranscribe = false
        var availCount = 0, prepareCount = 0, transcribeCount = 0, unloadCount = 0, lastLanguage: DictationLanguage?
        var prepCont: CheckedContinuation<Void, Never>?, transCont: CheckedContinuation<Void, Never>?

        init(_ kind: DictationEngineKind, _ modelID: String?) { self.kind = kind; self.modelID = modelID }
        func availability() async -> DictationEngineAvailability { availCount += 1; return avail }
        func knownAvailability() -> DictationEngineAvailability? { knownAvail }
        func prepare() async throws {
            prepareCount += 1
            if holdsPrepare { await withCheckedContinuation { prepCont = $0 } }
            if let prepareError { throw prepareError }
        }
        func transcribe(_ audio: DictationAudio, language: DictationLanguage) async throws -> String {
            transcribeCount += 1; lastLanguage = language
            if holdsTranscribe { await withCheckedContinuation { transCont = $0 } }
            return try transcript.get()
        }
        /// Like Whisper with several languages: reports `detects` as the language used.
        var detects: DictationLanguage?, lastLanguages: [DictationLanguage] = []
        func transcribe(_ audio: DictationAudio, languages: [DictationLanguage]) async throws -> (text: String, language: DictationLanguage) {
            lastLanguages = languages
            let text = try await transcribe(audio, language: languages.first ?? .automatic)
            return (text, detects ?? languages.first ?? .automatic)
        }
        func unload() { unloadCount += 1 }
        /// nil: the engine can't stream (like Whisper).
        var live: LiveFeed?
        func startLiveTranscription(language: DictationLanguage, onText: @escaping @Sendable (String) -> Void) -> DictationLiveTranscription? {
            guard let live else { return nil }
            live.starts += 1; live.onText = onText
            return DictationLiveTranscription(append: { chunk in live.lock.withLock { live.chunks.append(chunk) } },
                                              stop: { live.lock.withLock { live.stops += 1 } })
        }
    }

    private final class LiveFeed: @unchecked Sendable {
        let lock = NSLock()
        var starts = 0, stops = 0, chunks: [[Float]] = [], onText: (@Sendable (String) -> Void)?
    }

    private final class FakeCorrector: DictationTextCorrector {
        var avail: DictationCorrectorAvailability = .available
        var result: Result<String, Error> = .success("Hello, world.")
        var inputs: [String] = [], appNames: [String?] = [], prewarms: [(DictationLanguage, String?)] = []
        var languages: [DictationLanguage] = []
        func availability() -> DictationCorrectorAvailability { avail }
        func correct(_ text: String, language: DictationLanguage, appName: String?) async throws -> String {
            inputs.append(text); appNames.append(appName); languages.append(language); return try result.get()
        }
        func prewarm(language: DictationLanguage, appName: String?) { prewarms.append((language, appName)) }
    }

    @MainActor
    private final class Harness {
        private var jobs: [(id: Int, delay: TimeInterval, action: @MainActor () -> Void)] = []
        private var nextJobID = 0
        var audio = DictationAudio(samples: [Float](repeating: 0.2, count: 16_000))
        var recorderError: Error?, insertError: DictationError?
        var buildsRecorder = true, buildsEngine = true, buildsCorrector = true
        var mic: DictationAuthorization = .granted, ax = true, secure = false
        var micReqs = 0, axReqs = 0, correctorBuilds = 0, escapeArmed = false
        var frontmostPID = 42
        var texts: [String] = [], phases: [DictationPhase] = [], levels: [Float] = [], cues: [DictationSoundCue] = []
        var liveTexts: [String?] = []
        var readyCount = 0
        var recorders: [FakeRecorder] = [], engines: [FakeEngine] = []
        let corrector = FakeCorrector()
        var configureEngine: (FakeEngine) -> Void = { _ in }
        var session: DictationSession!

        nonisolated static let defaultPrefs = DictationPreferences(
            isEnabled: true, engine: .apple, whisperModelID: nil, languages: [DictationLanguage(identifier: "it")],
            correctionEnabled: false, activationMode: .tapOnly)

        init(_ prefs: DictationPreferences = Harness.defaultPrefs) {
            session = DictationSession(preferences: prefs, environment: .init(
                makeRecorder: { [unowned self] in
                    guard self.buildsRecorder else { return nil }
                    let r = FakeRecorder(self.audio); r.startError = self.recorderError; self.recorders.append(r); return r
                },
                makeEngine: { [unowned self] kind, p in
                    guard self.buildsEngine else { return nil }
                    let e = FakeEngine(kind, p.whisperModelID); self.configureEngine(e); self.engines.append(e); return e
                },
                makeCorrector: { [unowned self] in self.correctorBuilds += 1; return self.buildsCorrector ? self.corrector : nil },
                captureTarget: { [unowned self] in
                    let pid = self.frontmostPID
                    return .init(name: "Notes", isCurrent: { [unowned self] in self.frontmostPID == pid }) { [unowned self] text in
                        if let err = self.insertError { throw err }
                        self.texts.append(text)
                    }
                },
                microphoneAuthorization: { [unowned self] in self.mic },
                requestMicrophone: { [unowned self] in self.micReqs += 1 },
                isAccessibilityTrusted: { [unowned self] in self.ax },
                requestAccessibility: { [unowned self] in self.axReqs += 1 },
                isSecureInputActive: { [unowned self] in self.secure },
                showPhase: { [unowned self] in self.phases.append($0) },
                showInputLevel: { [unowned self] in self.levels.append($0) },
                playSound: { [unowned self] in self.cues.append($0) },
                schedule: { [unowned self] delay, action in
                    self.nextJobID += 1; let id = self.nextJobID
                    self.jobs.append((id, delay, action))
                    return { [weak self] in self?.jobs.removeAll { $0.id == id } }
                },
                setEscapeArmed: { [unowned self] in self.escapeArmed = $0 },
                showLiveTranscript: { [unowned self] in self.liveTexts.append($0) },
                showRecordingReady: { [unowned self] in self.readyCount += 1 }))
        }

        func isPending(_ delay: TimeInterval) -> Bool { jobs.contains { $0.delay == delay } }
        var pendingDelays: [TimeInterval] { jobs.map(\.delay) }
        @discardableResult func fire(_ delay: TimeInterval) -> Bool {
            guard let i = jobs.firstIndex(where: { $0.delay == delay }) else { return false }
            jobs.remove(at: i).action(); return true
        }
        func press(_ t: TimeInterval) { session.handle(.keyDown(at: t)) }
        func release(_ t: TimeInterval) { session.handle(.keyUp(at: t)) }
        func tapTwice() { press(0); release(0.1); settle(); press(2); release(2.1) }
        func settle(until done: () -> Bool = { false }, timeout: TimeInterval = 0.15) {
            let end = Date().addingTimeInterval(done() ? 0 : timeout)
            while !done(), Date() < end { RunLoop.current.run(until: Date().addingTimeInterval(0.002)) }
        }
        func settleIdle() { settle(until: { !self.session.phase.isBusy }, timeout: 2) }
    }

    @MainActor
    private static func vocabularyPipeline(_ suite: TestSuite) {
        var prefs = Harness.defaultPrefs
        prefs.vocabulary = [DictationVocabularyEntry(term: "Vorssaint", soundsLike: ["four saint"])]
        let plain = Harness(prefs)
        plain.configureEngine = { $0.transcript = .success("open four saint now") }
        plain.tapTwice(); plain.settleIdle()
        prefs.correctionEnabled = true
        let corrected = Harness(prefs)
        corrected.configureEngine = { $0.transcript = .success("open four saint now") }
        corrected.corrector.result = .success("Open vorssaint now.")
        corrected.tapTwice(); corrected.settleIdle()
        suite.expect(plain.texts == ["open Vorssaint now"]
                     && corrected.corrector.inputs == ["open Vorssaint now"] && corrected.texts == ["Open Vorssaint now."],
                     "the custom dictionary fixes the transcript before correction and the correction after it")
    }

    @MainActor
    private static func sessionPipeline(_ suite: TestSuite) {
        // Successful tap flow, levels, HUD phases, idle unload and engine reuse
        let h = Harness()
        h.press(0); h.release(0.1)
        h.settle(until: { h.recorders.last?.startCount == 1 })
        h.settle(until: { h.readyCount == 1 })
        suite.expect(h.readyCount == 1, "the HUD hears it once the microphone is open and the model is loaded")
        h.recorders.last?.onLevel?(0.4); h.recorders.last?.onLevel?(3)
        h.press(2); h.release(2.1); h.settleIdle()
        suite.expect(h.texts == ["hello world"] && h.session.phase == .idle && !h.escapeArmed
                     && h.phases == [.recording(.toggle), .transcribing, .inserting, .idle]
                     && h.levels == [0.4, 1] && h.cues == [.start, .stop]
                     && h.engines.last?.lastLanguage == DictationLanguage(identifier: "it")
                     && h.fire(DictationKeepLoaded.speechDefault.seconds) && h.engines.last?.unloadCount == 1,
                     "tap dictation records, streams clamped levels, inserts text and schedules idle unload")

        // Hold & quiet mode
        var quietPrefs = Harness.defaultPrefs; quietPrefs.soundTheme = .none
        quietPrefs.activationMode = .holdOnly
        let hold = Harness(quietPrefs)
        hold.press(0)
        suite.expect(hold.session.phase == .recording(.hold), "hold starts push-to-talk immediately")
        hold.release(1.5); hold.settleIdle()
        suite.expect(hold.texts == ["hello world"] && hold.cues.isEmpty, "hold inserts silently when sounds off")

        // Correction + prewarm + fallbacks
        var corrPrefs = Harness.defaultPrefs; corrPrefs.correctionEnabled = true
        let corr = Harness(corrPrefs)
        corr.tapTwice(); corr.settleIdle()
        suite.expect(corr.texts == ["Hello, world."] && corr.phases.contains(.correcting)
                     && corr.corrector.prewarms.count == 1 && corr.corrector.appNames == ["Notes"],
                     "correction prewarms with frontmost app and inserts corrected text")
        corr.corrector.result = .failure(DictationError.underlying("busy"))
        corr.tapTwice(); corr.settleIdle()
        suite.expect(corr.texts.last == "hello world", "failed correction falls back to raw transcript")
        corr.corrector.avail = .appleIntelligenceDisabled
        corr.tapTwice(); corr.settleIdle()
        suite.expect(corr.texts.last == "hello world", "unavailable corrector is skipped")

        // Several languages: the engine gets them all, Apple's primary is the first, the corrector the one used
        let it = DictationLanguage(identifier: "it"), es = DictationLanguage(identifier: "es")
        var multiPrefs = corrPrefs; multiPrefs.languages = [it, es]
        let multi = Harness(multiPrefs); multi.configureEngine = { $0.detects = es }
        multi.tapTwice(); multi.settleIdle()
        suite.expect(multi.engines.last?.lastLanguages == [it, es] && multi.engines.last?.lastLanguage == it
                     && multi.corrector.prewarms.first?.0 == it && multi.corrector.languages == [es]
                     && multi.texts == ["Hello, world."],
                     "several languages reach the engine and the corrector gets the language actually used")

        // A three-second hold can yield less audio when the microphone starts late.
        for count in [48_000, 1_600] {
            let short = Harness(quietPrefs)
            short.audio = DictationAudio(samples: [Float](repeating: 0.2, count: count))
            short.press(0); short.release(3); short.settleIdle()
            suite.expect(short.session.phase == .idle && short.engines.last?.transcribeCount == 1
                         && short.texts == ["hello world"], "dictation inserts speech from \(count) captured samples")
        }
        let empty = Harness(); empty.audio = DictationAudio(samples: [])
        empty.tapTwice(); empty.settleIdle()
        suite.expect(empty.session.phase == .idle && empty.engines.last?.transcribeCount == 0
                     && empty.texts.isEmpty && !empty.cues.contains(.failure), "empty capture ends quietly")

        let silent = Harness(); silent.audio = DictationAudio(samples: [Float](repeating: 0, count: 16_000))
        silent.tapTwice(); silent.settleIdle()
        suite.expect(silent.session.phase == .failed(.nothingRecognized) && silent.engines.last?.transcribeCount == 0
                     && silent.fire(DictationSession.errorDisplayDuration) && silent.session.phase == .idle,
                     "silence fails before engine and error auto-hides")
        let secInsert = Harness(); secInsert.insertError = .secureInputActive
        secInsert.tapTwice(); secInsert.settleIdle()
        suite.expect(secInsert.session.phase == .failed(.secureInputActive), "insertion refusal surfaces error")

        // Refused starts before mic opens (permissions, secure input, knownAvailability)
        let sec = Harness(); sec.secure = true; sec.press(0)
        let noAx = Harness(); noAx.ax = false; noAx.press(0)
        let deniedMic = Harness(); deniedMic.mic = .denied; deniedMic.press(0)
        let undetMic = Harness(); undetMic.mic = .undetermined; undetMic.press(0)
        suite.expect(sec.session.phase == .failed(.secureInputActive) && sec.recorders.isEmpty
                     && noAx.session.phase == .failed(.accessibilityPermissionDenied) && noAx.axReqs == 1
                     && deniedMic.session.phase == .failed(.microphonePermissionDenied)
                     && undetMic.session.phase == .idle && undetMic.micReqs == 1 && undetMic.recorders.isEmpty,
                     "secure input and missing permissions refuse before opening the microphone")

        for (avail, expected): (DictationEngineAvailability, DictationError) in [
            (.unsupported(.noModelSelected), .noModelSelected),
            (.unsupported(.modelMissing), .modelMissing),
            (.needsInstall(estimatedBytes: nil), .speechModelNotInstalled),
        ] {
            let ref = Harness(); ref.configureEngine = { $0.knownAvail = avail }; ref.press(0)
            ref.settle(until: { ref.engines.last?.availCount == 1 })
            suite.expect(ref.session.phase == .failed(expected) && ref.recorders.isEmpty && ref.cues == [.failure]
                         && ref.engines.last?.availCount == 1,
                         "engine known unavailable (\(expected)) refuses before mic opens and refreshes availability")
        }

        // Escape cancellation (recording & transcribing) and shortcut suspension
        let esc = Harness(); esc.configureEngine = { $0.holdsTranscribe = true }
        esc.tapTwice(); esc.settle(until: { esc.engines.last?.transCont != nil }, timeout: 2)
        esc.session.handle(.escape)
        esc.engines.last?.transCont?.resume(); esc.settle()
        suite.expect(esc.session.phase == .idle && esc.texts.isEmpty, "Escape cancels in-flight transcription")

        for expected in [DictationError.insertionFailed, .secureInputActive, .accessibilityPermissionDenied] {
            let delayed = Harness()
            delayed.configureEngine = { $0.holdsTranscribe = true }
            delayed.tapTwice()
            delayed.settle(until: { delayed.engines.last?.transCont != nil }, timeout: 2)
            if expected == .insertionFailed { delayed.frontmostPID += 1 }
            if expected == .secureInputActive { delayed.secure = true }
            if expected == .accessibilityPermissionDenied { delayed.ax = false }
            delayed.engines.last?.transCont?.resume()
            delayed.settleIdle()
            suite.expect(delayed.texts.isEmpty && delayed.session.phase == .failed(expected),
                         "a changed destination or permission prevents delayed insertion: \(expected)")
        }
        let suspended = Harness()
        suspended.configureEngine = { $0.holdsTranscribe = true }
        suspended.tapTwice()
        suspended.settle(until: { suspended.engines.last?.transCont != nil }, timeout: 2)
        suspended.session.shortcutWasSuspended()
        suspended.engines.last?.transCont?.resume()
        suspended.settle()
        suite.expect(suspended.session.phase == .idle && suspended.texts.isEmpty,
                     "session loss cancels delayed transcription before it can paste")

        var holdPrefs = Harness.defaultPrefs
        holdPrefs.activationMode = .holdOnly
        let interrupted = Harness(holdPrefs)
        interrupted.press(0)
        interrupted.session.shortcutWasSuspended()
        interrupted.release(1)
        suite.expect(interrupted.session.phase == .idle && interrupted.texts.isEmpty
                     && interrupted.recorders.first?.cancelCount == 1, "a lost release cancels hold recording")
        interrupted.press(2)
        suite.expect(interrupted.session.isRecording, "a fresh hold works after rearming")
        interrupted.session.shutDown()

        let susp = Harness(); susp.press(0); susp.session.shortcutWasSuspended()
        suite.expect(susp.session.phase == .idle && susp.recorders.last?.cancelCount ?? 0 >= 1, "shortcut suspension cancels recording")

        // Slow engine: microphone closes as soon as user stops, even while prepare() is still running
        let slow = Harness(); slow.configureEngine = { $0.holdsPrepare = true }
        slow.press(0); slow.release(0.1)
        slow.settle(until: { slow.recorders.last?.startCount == 1 && slow.engines.last?.prepCont != nil }, timeout: 2)
        slow.press(2); slow.release(2.1)
        slow.settle(until: { slow.recorders.last?.stopCount == 1 }, timeout: 2)
        suite.expect(slow.recorders.last?.stopCount == 1 && slow.engines.last?.transcribeCount == 0 && slow.session.phase == .transcribing,
                     "microphone closes immediately on stop while slow engine still loads")
        slow.engines.last?.prepCont?.resume(); slow.settleIdle()
        suite.expect(slow.texts == ["hello world"], "transcription finishes once slow engine is ready")

        // No time limit, engine switch, shutdown & residency
        let lim = Harness(); lim.press(0); lim.release(0.1); lim.settle(until: { lim.recorders.last?.startCount == 1 })
        let nothingScheduled = lim.pendingDelays.isEmpty
        lim.recorders.last?.onEnded?(); lim.settleIdle()
        suite.expect(nothingScheduled && lim.texts == ["hello world"],
                     "a recording has no time limit, and a microphone that ends on its own still gets transcribed")
        var sw = Harness.defaultPrefs; sw.engine = .whisper; sw.whisperModelID = "base"
        lim.session.apply(sw)
        suite.expect(lim.engines.first?.unloadCount == 1 && !lim.session.hasEngine, "engine change unloads previous engine")
        suite.expect(DictationWhisperModelResidency.change(from: nil, to: "base", isLaunch: true) == .keep
                     && DictationWhisperModelResidency.change(from: nil, to: "base", isLaunch: false) == .load
                     && DictationWhisperModelResidency.change(from: "base", to: nil, isLaunch: false) == .release,
                     "Whisper model residency loads on selection change, skips launch, releases on clear")
    }

    // MARK: - Live transcription

    @MainActor
    private static func liveTranscription(_ suite: TestSuite) {
        let flush = DictationSession.liveTranscriptInterval
        var livePrefs = Harness.defaultPrefs; livePrefs.liveTranscriptionEnabled = true

        // Partials are throttled to the latest one, then hidden when recording ends
        let feed = LiveFeed(), h = Harness(livePrefs)
        h.configureEngine = { $0.live = feed }
        h.press(0); h.release(0.1)
        h.settle(until: { h.recorders.last?.startCount == 1 })
        h.recorders.last?.onChunk?([0.1, 0.2])
        feed.onText?("hel"); feed.onText?("hello")
        h.settle()
        let beforeFlush = h.liveTexts
        h.fire(flush)
        feed.onText?("hello world"); h.settle(until: { h.isPending(flush) }); h.fire(flush)
        h.press(2); h.release(2.1); h.settleIdle()
        feed.onText?("late"); h.settle()
        suite.expect(feed.starts == 1 && feed.chunks == [[0.1, 0.2]] && beforeFlush.isEmpty
                     && h.liveTexts == ["hello", "hello world", nil] && feed.stops == 1 && h.recorders.last?.onChunk == nil
                     && !h.isPending(flush) && h.texts == ["hello world"],
                     "live partials reach the HUD throttled, stop with the recording, and the final transcript is inserted")

        // Escape while recording hides the bubble and stops the stream
        let cancelFeed = LiveFeed(), c = Harness(livePrefs)
        c.configureEngine = { $0.live = cancelFeed }
        c.press(0); c.release(0.1)
        c.settle(until: { c.recorders.last?.startCount == 1 })
        cancelFeed.onText?("hi"); c.settle(until: { c.isPending(flush) }); c.fire(flush)
        c.session.handle(.escape)
        cancelFeed.onText?("hi there"); c.settle()
        suite.expect(c.liveTexts == ["hi", nil] && cancelFeed.stops == 1 && c.session.phase == .idle && !c.isPending(flush),
                     "cancelling hides the live transcript and ignores later partials")

        // A failure while recording also hides it
        let failFeed = LiveFeed(), f = Harness(livePrefs)
        f.configureEngine = { $0.live = failFeed; $0.prepareError = DictationError.engineUnavailable }
        f.press(0); f.settle(until: { f.session.phase == .failed(.engineUnavailable) }, timeout: 2)
        suite.expect(f.liveTexts == [nil] && failFeed.stops == 1, "a failed dictation hides the live transcript")

        // The custom dictionary spells the user's words live too
        var vocabPrefs = livePrefs; vocabPrefs.vocabulary = [DictationVocabularyEntry(term: "Vorssaint", soundsLike: ["four saint"])]
        let vocabFeed = LiveFeed(), v = Harness(vocabPrefs)
        v.configureEngine = { $0.live = vocabFeed }
        v.press(0); v.settle(until: { v.recorders.last?.startCount == 1 })
        vocabFeed.onText?("open four saint"); v.settle(until: { v.isPending(flush) }); v.fire(flush)
        suite.expect(v.liveTexts == ["open Vorssaint"], "live transcript applies the custom dictionary")

        // Toggle off, or an engine that can't stream: never touched
        let offFeed = LiveFeed(), off = Harness()
        off.configureEngine = { $0.live = offFeed }
        off.tapTwice(); off.settleIdle()
        let unsupported = Harness(livePrefs)
        unsupported.tapTwice(); unsupported.settleIdle()
        suite.expect(offFeed.starts == 0 && off.liveTexts.isEmpty && off.recorders.last?.onChunk == nil && off.texts == ["hello world"]
                     && unsupported.liveTexts.isEmpty && unsupported.recorders.last?.onChunk == nil && unsupported.texts == ["hello world"],
                     "live transcription stays off when disabled or unsupported by the engine")

        var transcript = AppleSpeechLiveTranscript()
        suite.expect(transcript.update("Hello", isFinal: false) == "Hello"
                     && transcript.update("Hello there.", isFinal: true) == "Hello there."
                     && transcript.update("how are", isFinal: false) == "Hello there. how are"
                     && transcript.update("How are you?", isFinal: true) == "Hello there. How are you?",
                     "live transcript keeps finalized text and swaps the volatile tail")
        var keep = Harness.defaultPrefs
        keep.speechKeepLoaded = .minutes3
        let loaded = Harness(keep)
        loaded.press(0); loaded.release(0.1); loaded.settle(until: { loaded.recorders.last?.startCount == 1 })
        loaded.recorders.last?.onLevel?(0.4)
        loaded.press(2); loaded.release(2.1); loaded.settleIdle()
        suite.expect(loaded.isPending(180) && !loaded.isPending(DictationKeepLoaded.speechDefault.seconds)
                     && loaded.fire(180) && loaded.engines.last?.unloadCount == 1,
                     "the speech model stays loaded for the chosen time")
        var dropKeep = Harness.defaultPrefs
        dropKeep.speechKeepLoaded = .never
        let dropped = Harness(dropKeep)
        dropped.press(0); dropped.release(0.1); dropped.settle(until: { dropped.recorders.last?.startCount == 1 })
        dropped.recorders.last?.onLevel?(0.4)
        dropped.press(2); dropped.release(2.1); dropped.settleIdle()
        suite.expect(dropped.isPending(0) && dropped.fire(0) && dropped.engines.last?.unloadCount == 1,
                     "don't keep unloads the speech model as soon as the dictation ends")
        let stored = DictationPreferences.load(boolFor: { _ in false }, stringFor: {
            [DefaultsKey.dictationSpeechKeepLoaded: "15", DefaultsKey.dictationCorrectorKeepLoaded: "nonsense"][$0]
        })
        suite.expect(stored.speechKeepLoaded == .minutes15 && stored.correctorKeepLoaded == .correctorDefault
                     && DictationKeepLoaded.minutes3.seconds == 180 && DictationKeepLoaded.allCases.map(\.rawValue) == ["0", "3", "5", "10", "15"]
                     && DictationSettingsSupport.keepLoadedText(.minutes15, language: .enUS) == "15 minutes",
                     "keep loaded reads 3, 5, 10 or 15 minutes and falls back to the default")
        suite.expect(DictationKeepLoaded.never.seconds == 0
                     && DictationKeepLoaded.delay(0, afterUse: true) == 0
                     && DictationKeepLoaded.delay(0, afterUse: false) == DictationKeepLoaded.unusedWarmupLimit
                     && DictationKeepLoaded.delay(180, afterUse: false) == 180
                     && DictationSettingsSupport.keepLoadedText(.never, language: .es) == "No mantener",
                     "don't keep unloads a model right after use but not before the dictation it was loaded for")

        func local(_ id: String, streams: Bool) -> WhisperModelDescriptor {
            WhisperModelDescriptor(
                id: id, displayName: id, summary: "", family: "parakeet", fileName: "\(id).gguf",
                downloadURL: URL(string: "https://huggingface.co/handy-computer/\(id)-gguf/resolve/main/\(id).gguf")!,
                sizeBytes: 1, sha256: "", requiredMemoryBytes: 1, languages: ["en"],
                supportsLanguageDetection: false, supportsStreaming: streams, isCurated: true)
        }
        let strings = DictationStrings.enUS
        let note = { (engine: DictationEngineKind, model: WhisperModelDescriptor?) in
            DictationSettingsSupport.liveTranscriptionNote(engine: engine, selectedModel: model, strings: strings)
        }
        suite.expect(note(.apple, nil) == nil && note(.whisper, local("nemotron", streams: true)) == nil
                     && note(.whisper, nil) == strings.liveNeedsModel
                     && note(.whisper, local("canary", streams: false)) == "canary can’t transcribe live. Models marked Live can.",
                     "live transcription works with Apple and local models that stream, and says why otherwise")
    }

    // MARK: - HUD & control strings

    private static func hudAndStrings(_ suite: TestSuite) {
        let en = DictationControlStrings.enUS
        suite.expect(DictationHUDContent.make(for: .idle, strings: en) == nil
                     && DictationHUDContent.make(for: .failed(.cancelled), strings: en) == nil
                     && DictationHUDContent.make(for: .recording(.hold), strings: en)?.detail?.contains(en.hudReleaseToFinish) == true
                     && DictationHUDContent.make(for: .recording(.toggle), strings: en)?.detail?.contains(en.hudPressAgainToFinish) == true
                     && DictationHUDContent.make(for: .inserting, strings: en)?.detail == nil,
                     "HUD content maps every dictation phase")

        let errors: [DictationError] = [
            .microphonePermissionDenied, .speechPermissionDenied, .accessibilityPermissionDenied, .noInputDevice,
            .noModelSelected, .modelMissing, .speechModelNotInstalled, .engineUnavailable,
            .nothingRecognized, .secureInputActive, .insertionFailed,
            .cloudNotConfigured, .cloudAuthenticationFailed, .cloudRateLimited, .cloudRequestFailed,
        ]
        for lang in AppLanguage.allCases {
            let cs = FeatureStrings.dictationControl(lang)
            let ds = FeatureStrings.dictation(lang)
            let positions = DictationHUDPosition.allCases.map(ds.hudPositionName(for:))
            suite.expect(!ds.hudPositionLabel.isEmpty && !positions.contains("") && Set(positions).count == positions.count,
                         "HUD position choices are distinct in \(lang)")
            let msgs = errors.map(cs.message(for:))
            suite.expect(Set(msgs).count == errors.count && !msgs.contains("") && cs.message(for: .underlying("secret")) == cs.errorGeneric,
                         "control error messages are distinct and hide diagnostics in \(lang)")
            let vals = Mirror(reflecting: ds).children.compactMap { $0.value as? String }
            suite.expect(!vals.isEmpty && vals.allSatisfy { !$0.isEmpty && !$0.contains("\u{2014}") && !$0.contains("...") },
                         "dictation settings strings are filled and formatted cleanly in \(lang)")
        }

        var hist = DictationLevelHistory(count: 3)
        hist.append(0.5); hist.append(2); hist.append(.nan); hist.append(-1)
        suite.expect(hist.bars == [1, 0, 0], "HUD level history clamps and scrolls")
        hist.reset()
        suite.expect(hist.bars == [0, 0, 0], "HUD level history resets")

        var meter = DictationHUDMeter(), input = DictationInputLevelMeter()
        meter.append(input.update(rms: 1))
        for _ in 0..<10 { meter.append(input.update(rms: 0)) }
        suite.expect(!meter.expanded, "HUD ignores the smoothed tail of a loud click")
        for _ in 0..<8 { meter.append(input.update(rms: 0.02)) }
        suite.expect(meter.expanded && (meter.history.bars.last ?? 0) > 0, "sustained speech expands the HUD")
        meter.append(0)
        suite.expect(meter.expanded && meter.history.bars.allSatisfy { $0 == 0 }, "silence leaves an expanded row of dots")

        let longText = String(repeating: "older words ", count: 200) + "most recent 🗣️"
        let tail = DictationHUD.transcriptTail(longText) ?? ""
        suite.expect(tail.count <= 512 && tail.hasSuffix("most recent 🗣️")
                     && DictationHUD.transcriptTail(" revised ") == "revised"
                     && DictationHUD.transcriptTail(" \n") == nil && DictationHUD.transcriptTail(nil) == nil,
                     "HUD limits layout to the latest transcript, accepts rewrites and clears empty partials")

        let screen = CGRect(x: -1440, y: 100, width: 1440, height: 880)
        let bottom = DictationHUDPosition.bottom.panelFrame(in: screen)
        let top = DictationHUDPosition.top.panelFrame(in: screen)
        let center = DictationHUDPosition.center.panelFrame(in: screen)
        let left = DictationHUDPosition.left.panelFrame(in: screen)
        let right = DictationHUDPosition.right.panelFrame(in: screen)
        let inset = DictationHUDPosition.inset
        suite.expect(bottom.midX == screen.midX && top.midX == screen.midX
                     && bottom.minY + inset == screen.minY + 28 && top.maxY - inset == screen.maxY - 28,
                     "HUD top and bottom respect visible screen margins on a secondary display")
        suite.expect(center.midX == screen.midX && left.minX + inset == screen.minX + 28
                     && right.maxX - inset == screen.maxX - 28
                     && [center, left, right].allSatisfy { $0.minY + inset + DictationHUDPosition.pillHeight / 2 == screen.midY }
                     && DictationHUDPosition.hidden.panelFrame(in: screen) == .zero,
                     "HUD centers the pill independently of transcript space and omits a hidden panel")
    }

    // MARK: - Settings support & view model

    private static func settingsSupport(_ suite: TestSuite) {
        typealias S = DictationSettingsSupport
        let en = DictationStrings.enUS

        suite.expect(S.appleStatus(availability: nil, installState: .idle, usesLegacyRecognizer: false) == .checking
                     && S.appleStatus(availability: .available, installState: .idle, usesLegacyRecognizer: true) == .ready(legacy: true)
                     && S.appleStatus(availability: .needsInstall(estimatedBytes: 5), installState: .installing(progress: 0.4), usesLegacyRecognizer: false) == .installing(progress: 0.4)
                     && S.appleStatus(availability: .needsInstall(estimatedBytes: 5), installState: .failed(.engineUnavailable), usesLegacyRecognizer: false) == .failed
                     && S.appleStatus(availability: .available, installState: .failed(.engineUnavailable), usesLegacyRecognizer: false) == .ready(legacy: false)
                     && DictationAppleStatus.needsInstall(estimatedBytes: nil).showsInstallButton
                     && !DictationAppleStatus.ready(legacy: false).showsInstallButton
                     && S.appleInstallTitle(.needsInstall(estimatedBytes: 250_000_000), strings: en).contains(S.fileSizeText(250_000_000)),
                     "Apple status folding and install button title work")

        let catalog = [WhisperModelCatalog.model(id: "whisper-tiny")!, WhisperModelCatalog.model(id: "whisper-base.en")!, WhisperModelCatalog.model(id: "whisper-large-v3")!]
        let medium = WhisperBenchmark(errorPercent: ["en": 4.64, "es": 3.8], secondsPer30s: 7.34, languageCount: 99)
        suite.expect(S.modelMatches(WhisperModelCatalog.model(id: "whisper-medium")!, benchmark: medium, query: "", language: .enUS)
                     && S.modelMatches(WhisperModelCatalog.model(id: "whisper-medium")!, benchmark: medium, query: "medi", language: .enUS)
                     && S.modelMatches(WhisperModelCatalog.model(id: "whisper-medium")!, benchmark: medium, query: "spanish", language: .enUS)
                     && S.modelMatches(WhisperModelCatalog.model(id: "whisper-medium")!, benchmark: medium, query: "español", language: .es)
                     && S.modelMatches(WhisperModelCatalog.model(id: "parakeet-unified-en-0.6b")!, benchmark: nil, query: "parakeet", language: .enUS)
                     && S.modelMatches(WhisperModelCatalog.model(id: "whisper-small.en")!, benchmark: nil, query: "english", language: .enUS)
                     && !S.modelMatches(WhisperModelCatalog.model(id: "whisper-small.en")!, benchmark: nil, query: "Spanish", language: .enUS),
                     "model search matches names, families and supported languages")
        suite.expect(WhisperModelStore.remainingSeconds(elapsed: 10, downloaded: 100, left: 300) == 30
                     && WhisperModelStore.remainingSeconds(elapsed: 0.5, downloaded: 100, left: 300) == nil
                     && WhisperModelStore.remainingSeconds(elapsed: 10, downloaded: 0, left: 300) == nil
                     && S.remainingText(125, strings: en, language: .enUS).hasPrefix("About 2")
                     && S.remainingText(40, strings: en, language: .enUS).hasPrefix("About 40"),
                     "download time left comes from the average speed, in whole units")
        suite.expect(S.compatibilityBadgeText(.recommended, strings: en) == en.badgeRecommended
                     && S.compatibilityBadgeText(.compatible, strings: en) == en.badgeWorks
                     && S.compatibilityReasonText(.incompatible(.insufficientMemory(requiredBytes: 3_900_000_000, physicalBytes: 8_589_934_592)), strings: en, language: .enUS) != nil
                     && S.compatibilityReasonText(.compatible, strings: en, language: .enUS) == nil
                     && S.unsupportedLanguagesText(WhisperModelCatalog.model(id: "whisper-small.en")!,
                                                   languages: [DictationLanguage(identifier: "en"), DictationLanguage(identifier: "es"), DictationLanguage(identifier: "it")],
                                                   strings: en, language: .enUS) == "Doesn’t support Spanish and Italian."
                     && S.unsupportedLanguagesText(WhisperModelCatalog.model(id: "whisper-small")!, languages: [DictationLanguage(identifier: "es")],
                                                   strings: en, language: .enUS) == nil
                     && S.storeErrorText(.checksumMismatch, strings: en) == en.downloadVerificationFailed
                     && S.storeErrorText(.httpStatus(500), strings: en) == en.downloadFailed,
                     "model badges, compatibility reasons, store errors and ratings map cleanly")

        // Model catalog toolbar: language ordering, accuracy language, filtering and sorting
        let orderedLangs = S.orderCatalogLanguages(
            ["fr", "en", "es", "de", "ja"],
            dictationLanguages: [DictationLanguage(identifier: "es-ES")],
            preferredIdentifiers: ["ja-JP", "en-US"],
            language: .enUS)
        suite.expect(orderedLangs == ["es", "ja", "en", "fr", "de"]
                     && S.accuracyLanguage(filterLanguages: ["fr", "en"], dictationLanguages: [DictationLanguage(identifier: "es")]) == "fr"
                     && S.accuracyLanguage(filterLanguages: [], dictationLanguages: [DictationLanguage(identifier: "es-ES")]) == "es"
                     && S.accuracyLanguage(filterLanguages: [], dictationLanguages: []) == "en",
                     "catalog language ordering and accuracy language follow user selection and system locales")

        let parakeet = WhisperModelCatalog.model(id: "parakeet-unified-en-0.6b")!
        let cohere = WhisperModelCatalog.model(id: "cohere-transcribe-2.0-nano")!
        let whisperSmall = WhisperModelCatalog.model(id: "whisper-small")!
        let gigaam = WhisperModelCatalog.model(id: "gigaam-v3-e2e-rnnt")!
        let sample = [parakeet, cohere, whisperSmall, gigaam]
        let sampleBench: [String: WhisperBenchmark] = [
            parakeet.id: .init(errorPercent: ["en": 3.99], secondsPer30s: 1.19, languageCount: 1),
            cohere.id: .init(errorPercent: ["en": 4.05, "es": 3.31], secondsPer30s: 0.96, languageCount: 14),
            whisperSmall.id: .init(errorPercent: ["en": 6.51, "es": 5.92], secondsPer30s: 2.57, languageCount: 99),
        ]
        let states: [String: WhisperModelInstallState] = [
            whisperSmall.id: .installed,
            parakeet.id: .downloading(receivedBytes: 100, expectedBytes: 1_000),
        ]
        let compat = Dictionary(uniqueKeysWithValues: sample.map { ($0.id, WhisperModelCompatibility.compatible) })
        func browse(search: String = "", langs: [String] = [], downloadedOnly: Bool = false,
                    sort: WhisperModelSort = .recommended, accLang: String = "en", selected: String? = nil) -> [String] {
            S.filterAndSortModels(
                sample, search: search, filterLanguages: langs, downloadedOnly: downloadedOnly,
                sort: sort, accuracyLanguage: accLang, selectedID: selected,
                state: { states[$0] ?? .notInstalled }, compatibilities: compat,
                benchmark: { sampleBench[$0.id] }, appLanguage: .enUS
            ).map(\.id)
        }
        suite.expect(browse(langs: ["en", "es"]) == [whisperSmall.id, cohere.id]
                     && browse(downloadedOnly: true) == [whisperSmall.id]
                     && browse(search: "russian") == [whisperSmall.id, gigaam.id]
                     && browse(sort: .size) == [whisperSmall.id, gigaam.id, cohere.id, parakeet.id]
                     && browse(sort: .accuracy, accLang: "es") == [cohere.id, whisperSmall.id, parakeet.id, gigaam.id]
                     && browse(sort: .speed) == [cohere.id, parakeet.id, whisperSmall.id, gigaam.id]
                     && browse(sort: .recommended, selected: whisperSmall.id).first == whisperSmall.id
                     && browse(sort: .recommended, selected: nil).prefix(2) == [whisperSmall.id, parakeet.id],
                     "catalog toolbar filters by all selected languages/downloaded/search and sorts by recommended, size, accuracy and speed")

        func vendorOf(_ id: String) -> DictationModelVendor? { WhisperModelCatalog.model(id: id).map(WhisperModelCatalog.vendor(of:)) }
        suite.expect(vendorOf("whisper-large-v3-turbo") == .openAI && vendorOf("parakeet-tdt-0.6b-v3") == .nvidia
                     && vendorOf("canary-1b-v2") == .nvidia && vendorOf("cohere-transcribe-2.0") == .cohere
                     && vendorOf("Qwen3-ASR-0.6B") == .alibaba && vendorOf("granite-speech-4.1-2b") == .ibm
                     && vendorOf("Voxtral-Mini-3B-2507") == .mistral && vendorOf("gigaam-v3-e2e-rnnt") == .sber
                     && vendorOf("medasr") == .google && vendorOf("Breeze-ASR-25") == .mediaTek
                     && vendorOf("parakeet-ultra") == .community && vendorOf("orukeet") == .community,
                     "speech models are credited to the company behind their family, fine-tunes to whoever made them")
        suite.expect(WhisperModelCatalog.bundled.models.filter { WhisperModelCatalog.vendor(of: $0) == .community }.count == 3,
                     "only the three community fine-tunes in the bundled speech catalog have no company")
        suite.expect(S.filterAndSortModels(
                         sample, search: "", filterLanguages: [], vendor: .openAI, downloadedOnly: false,
                         sort: .recommended, accuracyLanguage: "en", selectedID: nil,
                         state: { states[$0] ?? .notInstalled }, compatibilities: compat,
                         benchmark: { sampleBench[$0.id] }, appLanguage: .enUS).map(\.id) == [whisperSmall.id]
                     && browse(search: "nvidia") == [parakeet.id],
                     "the company filter and search narrow speech models to one company")
        let choices = S.vendorChoices([.openAI, .community, .nvidia, .openAI, .alibaba], strings: .enUS)
        suite.expect(choices.map(\.vendor) == [.nvidia, .openAI, .alibaba, .community]
                     && choices.map(\.count) == [1, 2, 1, 1]
                     && S.vendorName(.community, strings: .es) == "Comunidad",
                     "company filter choices are alphabetical with counts, community last and translated")

        suite.expect(S.includingActiveModel([cohere], active: whisperSmall) == [whisperSmall, cohere]
                     && S.includingActiveModel([cohere, whisperSmall], active: whisperSmall) == [cohere, whisperSmall]
                     && S.includingActiveModel([], active: nil).isEmpty,
                     "the active speech model remains visible exactly once when filtering")
        suite.expect(S.whisperPrompt(selectedID: nil, installedIDs: []) == .downloadOne
                     && S.whisperPrompt(selectedID: nil, installedIDs: ["whisper-tiny"]) == .chooseOne
                     && S.whisperPrompt(selectedID: "whisper-large-v3", installedIDs: ["whisper-tiny"]) == .selectedMissing
                     && S.whisperPrompt(selectedID: "whisper-tiny", installedIDs: ["whisper-tiny"]) == .none,
                     "model section prompts match installed/selected state")

        let it = DictationLanguage(identifier: "it"), es = DictationLanguage(identifier: "es")
        let appleLangs = S.languageOptions(engine: .apple, appleLocaleIdentifiers: ["it-IT", "en-US"],
                                           selected: [DictationLanguage(identifier: "fr-CA"), it], language: .enUS)
        suite.expect(appleLangs.map(\.id) == ["en", "fr-CA", "it"]
                     && S.languageOptions(engine: .whisper, appleLocaleIdentifiers: [], selected: [], language: .enUS).count == WhisperModelCatalog.languageIdentities().count
                     && S.languageNoteShowsEnglishOnly(engine: .whisper, selectedModel: catalog[1], languages: [it])
                     && S.languageNoteShowsEnglishOnly(engine: .whisper, selectedModel: catalog[1], languages: [])
                     && S.languageNoteShowsEnglishOnly(engine: .whisper, selectedModel: catalog[1], languages: [DictationLanguage(identifier: "en"), es])
                     && !S.languageNoteShowsEnglishOnly(engine: .whisper, selectedModel: catalog[1], languages: [DictationLanguage(identifier: "en-GB")]),
                     "language options filter for Apple, keep saved choices and warn when selected model misses a language")

        suite.expect(S.toggling(es, in: [it]) == [it, es] && S.toggling(it, in: [it, es]) == [es]
                     && S.languagesText([it, es], language: .enUS) == "Italian and Spanish"
                     && S.languagesText([es], language: .es) == "Español",
                     "language toggles keep selection order")
        let fr = DictationLanguage(identifier: "fr")
        let selected = [it, es, fr]
        let reordered = S.movingLanguage(fr, to: 0, in: selected)
        suite.expect(reordered == [fr, it, es]
                     && S.movingLanguage(it, to: 2, in: selected) == [es, fr, it]
                     && S.movingLanguage(fr, to: 1, in: selected) == [it, fr, es]
                     && S.movingLanguage(es, to: 1, in: selected) == selected,
                     "dragging in either direction lands at the intended priority and preserves the other languages")
        suite.expect(S.movingLanguage(fr, to: -5, in: selected) == reordered
                     && S.movingLanguage(it, to: 10, in: selected) == [es, fr, it]
                     && S.movingLanguage(fr, to: 0, in: [it]) == [it],
                     "moves clamp to the ends and ignore a removed language")
        let restored = DictationPreferences.load(boolFor: { _ in false },
            stringFor: { $0 == DefaultsKey.dictationLanguage ? reordered.storageValue : nil })
        suite.expect(restored.languages == reordered && restored.language == fr
                     && S.accuracyLanguage(filterLanguages: [], dictationLanguages: restored.languages) == "fr"
                     && S.toggling(fr, in: restored.languages).first == it,
                     "the saved order drives the primary language and accuracy ranking, including after removal")

        suite.expect(S.correctorExplanation(.available, strings: en) == nil
                     && S.correctorExplanation(.appleIntelligenceDisabled, strings: en) != nil
                     && S.percentText(0.425, language: .enUS).contains("42"),
                     "correction explanation and formatters work")
    }

    @MainActor
    private final class FakeAppleSpeech: DictationAppleSpeechStatusProviding {
        let objectWillChange = ObservableObjectPublisher()
        var installState: AppleSpeechEngine.InstallState = .idle
        let usesLegacyRecognizer = false
        var answers: [String: DictationEngineAvailability] = [:]
        var defaultAnswer: DictationEngineAvailability = .needsInstall(estimatedBytes: 42)
        var slowLanguages: Set<String> = []
        var perm: DictationAuthorization? = .undetermined
        var installs = 0, cancels = 0

        func availability(for language: DictationLanguage) async -> DictationEngineAvailability {
            let id = language.identifier ?? ""
            if slowLanguages.contains(id) { try? await Task.sleep(nanoseconds: 250_000_000) }
            return answers[id] ?? defaultAnswer
        }
        func supportedLocaleIdentifiers() async -> [String] { ["en-US", "it-IT"] }
        func startInstall() { installs += 1 }
        func cancelInstall() { cancels += 1 }
        func speechPermission() -> DictationAuthorization? { perm }
        func requestSpeechPermission() async -> Bool { perm = .granted; return true }
    }

    @MainActor
    private static func settingsViewModel(_ suite: TestSuite) {
        let apple = FakeAppleSpeech()
        let corrector = FakeCorrector(); corrector.avail = .modelNotReady
        let model = DictationSettingsModel(models: nil, appleSpeech: apple, corrector: corrector)
        func spin(_ cond: () -> Bool, for sec: TimeInterval = 2) {
            let end = Date().addingTimeInterval(sec)
            while !cond() && Date() < end { RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(0.01)) }
        }

        model.refresh(language: DictationLanguage(identifier: "it"))
        spin { model.appleAvailability != nil }
        suite.expect(model.appleAvailability == .needsInstall(estimatedBytes: 42)
                     && model.appleLocaleIdentifiers == ["en-US", "it-IT"]
                     && model.correctorAvailability == .modelNotReady && model.speechPermission == .undetermined,
                     "settings model refreshes availability, locales, corrector and permission")

        apple.installState = .installing(progress: 0.3); apple.objectWillChange.send()
        suite.expect(model.appleStatus == .installing(progress: 0.3), "install progress surfaces immediately")
        spin({ false }, for: 0.05)
        apple.defaultAnswer = .available; apple.installState = .idle; apple.objectWillChange.send()
        spin { model.appleAvailability == .available }
        suite.expect(model.appleStatus == .ready(legacy: false), "install completion refreshes engine status")

        model.requestSpeechPermission()
        spin { model.speechPermission == .granted }
        suite.expect(model.speechPermission == .granted, "speech permission request updates state")

        // Rapid language switches never display stale status
        apple.answers = ["it": .available, "fr": .unsupported(.languageNotSupported("fr")), "de": .needsInstall(estimatedBytes: 7)]
        apple.slowLanguages = ["fr"]
        model.refreshApple(language: DictationLanguage(identifier: "it")); spin { model.appleAvailability == .available }
        model.refreshApple(language: DictationLanguage(identifier: "fr"))
        suite.expect(model.appleAvailability == nil && model.appleStatus == .checking, "switching language resets status to checking")
        model.refreshApple(language: DictationLanguage(identifier: "de"))
        spin { model.appleAvailability != nil }; spin({ false }, for: 0.35)
        suite.expect(model.appleAvailability == .needsInstall(estimatedBytes: 7), "latest language wins over slower previous check")
    }

    // MARK: - Microphone & transcription test tools

    private static func testHelpersAndWAV(_ suite: TestSuite) {
        suite.expect(DictationTestFormatting.formatDuration(-5) == "0:00"
                     && DictationTestFormatting.formatDuration(.nan) == "0:00"
                     && DictationTestFormatting.formatDuration(.infinity) == "0:00"
                     && DictationTestFormatting.formatDuration(0) == "0:00"
                     && DictationTestFormatting.formatDuration(3.9) == "0:03"
                     && DictationTestFormatting.formatDuration(10) == "0:10"
                     && DictationTestFormatting.formatDuration(65.4) == "1:05"
                     && DictationTestFormatting.formatDuration(600) == "10:00",
                     "test duration formatter handles bounds, non-finite values and mm:ss layout")

        var wave = DictationTestWaveformHistory(count: 4)
        wave.append(0.25); wave.append(1.5); wave.append(.nan); wave.append(-0.4)
        suite.expect(wave.bars == [0.25, 1, 0, 0], "test waveform history scrolls and clamps values")
        wave.reset()
        suite.expect(wave.bars == [0, 0, 0, 0], "test waveform history resets to zeros")

        let wav = DictationWAVEncoder.encode(samples: [-1.5, 0, 1.5, .nan], sampleRate: 16_000)
        func u16(_ offset: Int) -> UInt16 {
            UInt16(wav[offset]) | (UInt16(wav[offset + 1]) << 8)
        }
        func u32(_ offset: Int) -> UInt32 {
            UInt32(wav[offset]) | (UInt32(wav[offset + 1]) << 8)
                | (UInt32(wav[offset + 2]) << 16) | (UInt32(wav[offset + 3]) << 24)
        }
        func i16(_ offset: Int) -> Int16 { Int16(bitPattern: u16(offset)) }
        let riff = String(data: wav.subdata(in: 0..<4), encoding: .ascii)
        let format = String(data: wav.subdata(in: 8..<12), encoding: .ascii)
        let fmtChunk = String(data: wav.subdata(in: 12..<16), encoding: .ascii)
        let dataChunk = String(data: wav.subdata(in: 36..<40), encoding: .ascii)
        suite.expect(wav.count == 44 + 8
                     && riff == "RIFF" && format == "WAVE" && fmtChunk == "fmt " && dataChunk == "data"
                     && u32(4) == 44 && u32(16) == 16 && u16(20) == 1 && u16(22) == 1
                     && u32(24) == 16_000 && u32(28) == 32_000 && u16(32) == 2 && u16(34) == 16
                     && u32(40) == 8
                     && i16(44) == -32_767 && i16(46) == 0 && i16(48) == 32_767 && i16(50) == 0,
                     "WAV encoder writes a canonical 16-bit mono PCM header and clamped samples")

        let emptyWav = DictationWAVEncoder.encode(samples: [], sampleRate: 16_000)
        suite.expect(emptyWav.count == 44, "WAV encoder handles empty sample arrays")

    }

    @MainActor
    private final class FakePlayback: DictationAudioPlayback {
        let data: Data
        var duration: TimeInterval
        var currentTime: TimeInterval = 0
        var isPlaying = false
        var onFinish: (@MainActor () -> Void)?
        var playSucceeds = true
        var playCalls = 0, pauseCalls = 0, stopCalls = 0

        init(data: Data, duration: TimeInterval = 3.0) {
            self.data = data
            self.duration = duration
        }
        func play() -> Bool {
            playCalls += 1
            guard playSucceeds else { return false }
            isPlaying = true
            return true
        }
        func pause() { pauseCalls += 1; isPlaying = false }
        func stop() { stopCalls += 1; isPlaying = false }
    }

    @MainActor
    private static func spinUntil(_ cond: () -> Bool, for sec: TimeInterval = 2) {
        let end = Date().addingTimeInterval(sec)
        while !cond() && Date() < end {
            RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(0.01))
        }
    }

    @MainActor
    private static func microphoneTester(_ suite: TestSuite) {
        var now: TimeInterval = 100
        var timers: [(id: Int, action: @MainActor () -> Void)] = []
        var nextTimerID = 0
        var recorders: [FakeRecorder] = []
        var playbacks: [FakePlayback] = []
        var audio = DictationAudio(samples: [Float](repeating: 0.25, count: 48_000)) // 3s at 16 kHz
        var buildsRecorder = true
        var recorderError: Error?
        var playbackThrows = false
        var accessCount = 0
        var deniedCount = 0

        let tester = DictationMicrophoneTester(environment: .init(
            makeRecorder: {
                guard buildsRecorder else { return nil }
                let r = FakeRecorder(audio)
                r.startError = recorderError
                recorders.append(r)
                return r
            },
            makePlayback: { data in
                if playbackThrows { throw DictationError.underlying("cannot decode") }
                let p = FakePlayback(data: data, duration: 3.0)
                playbacks.append(p)
                return p
            },
            now: { now },
            scheduleRepeating: { _, action in
                nextTimerID += 1
                let id = nextTimerID
                timers.append((id, action))
                return { timers.removeAll { $0.id == id } }
            },
            onMicrophoneAccess: { accessCount += 1 },
            onMicrophonePermissionDenied: { deniedCount += 1 }
        ))

        func tickTimers() {
            for entry in timers { entry.action() }
        }

        // Record, receive levels, auto-stop at 10s, play, seek, finish, replay, discard
        tester.start()
        spinUntil { tester.phase == .recording }
        suite.expect(tester.phase == .recording && accessCount == 1 && recorders.count == 1,
                     "microphone tester starts recording and notifies microphone access")

        recorders.last?.onLevel?(0.75)
        suite.expect(tester.inputLevel == 0.75 && tester.waveform.bars.last == 0.75,
                     "microphone tester updates live input level and waveform history")

        now = 104.2
        tickTimers()
        suite.expect(tester.elapsed > 4.0 && tester.phase == .recording,
                     "microphone tester updates elapsed recording time")

        now = 110.0
        tickTimers()
        spinUntil { if case .ready = tester.phase { return true }; return false }
        guard case .ready(let readyDuration) = tester.phase, let player = playbacks.last else {
            suite.expect(false, "microphone tester auto-stops at 10 seconds and enters ready state")
            return
        }
        suite.expect(readyDuration == 3.0 && player.data.count == 44 + 2 * audio.samples.count,
                     "microphone tester auto-stops at 10 seconds and passes an in-memory WAV to playback")

        let decoded = try? DictationAVAudioPlayback(data: player.data)
        suite.expect(abs((decoded?.duration ?? 0) - readyDuration) < 0.01,
                     "AVAudioPlayer decodes the in-memory microphone sample with its original duration")
        tester.togglePlayback()
        suite.expect(tester.isPlaying && player.playCalls == 1, "togglePlayback starts audio playback")
        player.currentTime = 1.5
        tickTimers()
        suite.expect(tester.playbackPosition == 1.5, "playback timer updates scrubber position")

        tester.seek(to: 2.2)
        suite.expect(tester.playbackPosition == 2.2 && player.currentTime == 2.2, "seek updates player and position")
        tester.seek(to: 99)
        suite.expect(tester.playbackPosition == 3.0 && player.currentTime == 3.0, "seek clamps to duration")

        tester.togglePlayback()
        suite.expect(!tester.isPlaying && player.pauseCalls == 1, "togglePlayback pauses active playback")

        tester.togglePlayback()
        player.onFinish?()
        suite.expect(!tester.isPlaying && tester.playbackPosition == 3.0, "natural end stops playback at duration")

        tester.togglePlayback()
        suite.expect(tester.isPlaying && player.currentTime == 0, "playing again from the end restarts at 0")

        player.playSucceeds = false
        tester.togglePlayback() // pause
        tester.togglePlayback() // try to play -> fail
        suite.expect(!tester.isPlaying && tester.playbackFailed, "playback failure surfaces inline error")

        tester.cancel()
        suite.expect(tester.phase == .idle && player.onFinish == nil && player.stopCalls == 1,
                     "discarding stops playback and clears its callback")

        // Error paths
        buildsRecorder = false
        tester.start()
        suite.expect(tester.phase == .failed(.noInputDevice), "missing input device reports noInputDevice")
        buildsRecorder = true

        recorderError = DictationError.microphonePermissionDenied
        tester.start()
        spinUntil { tester.phase == .failed(.microphonePermissionDenied) }
        suite.expect(tester.phase == .failed(.microphonePermissionDenied) && deniedCount == 1,
                     "denied microphone reports error and triggers permission refresh")
        recorderError = nil

        audio = DictationAudio(samples: [])
        tester.start()
        spinUntil { tester.phase == .recording }
        tester.stopRecording()
        spinUntil { tester.phase == .failed(.noAudioRecorded) }
        suite.expect(tester.phase == .failed(.noAudioRecorded), "empty capture reports noAudioRecorded")

        audio = DictationAudio(samples: [Float](repeating: 0.25, count: 16_000))
        tester.start()
        spinUntil { tester.phase == .recording }
        tester.handleSelectedDeviceDisconnected()
        suite.expect(tester.phase == .failed(.microphoneDisconnected), "selected device disconnect ends recording with error")

        playbackThrows = true
        tester.start()
        spinUntil { tester.phase == .recording }
        tester.stopRecording()
        spinUntil { tester.phase == .failed(.playbackFailed) }
        suite.expect(tester.phase == .failed(.playbackFailed) && !tester.isPlaying,
                     "playback init failure reports playbackFailed without starting playback")
    }

    @MainActor
    private static func transcriptionTester(_ suite: TestSuite) {
        var now: TimeInterval = 50
        var timers: [(id: Int, action: @MainActor () -> Void)] = []
        var nextTimerID = 0
        var prefs = DictationPreferences(
            isEnabled: true, engine: .apple, whisperModelID: nil,
            languages: [DictationLanguage(identifier: "en")],
            correctionEnabled: true, activationMode: .tapOnly,
            liveTranscriptionEnabled: true,
            vocabulary: [DictationVocabularyEntry(term: "Vorssaint", soundsLike: ["four saint"])]
        )
        var audio = DictationAudio(samples: [Float](repeating: 0.2, count: 16_000))
        var recorderError: Error?
        var buildsRecorder = true
        var recorders: [FakeRecorder] = []
        var engine = FakeEngine(.apple, nil)
        let live = LiveFeed()
        engine.live = live
        engine.transcript = .success("  hello four saint  ")
        var micDenied = 0
        var speechDenied = 0

        let tester = DictationTranscriptionTester(environment: .init(
            loadPreferences: { prefs },
            makeRecorder: {
                guard buildsRecorder else { return nil }
                let r = FakeRecorder(audio)
                r.startError = recorderError
                recorders.append(r)
                return r
            },
            makeEngine: { _ in engine },
            now: { now },
            scheduleRepeating: { _, action in
                nextTimerID += 1
                let id = nextTimerID
                timers.append((id, action))
                return { timers.removeAll { $0.id == id } }
            },
            onMicrophonePermissionDenied: { micDenied += 1 },
            onSpeechPermissionDenied: { speechDenied += 1 }
        ))

        // Full path with live streaming + dictionary application (cleanup skipped)
        tester.start()
        spinUntil { tester.phase == .recording }
        suite.expect(tester.phase == .recording && live.starts == 1 && recorders.last?.onChunk != nil,
                     "transcription tester streams live transcription when enabled")

        live.onText?("testing four saint")
        spinUntil { tester.liveTranscript == "testing Vorssaint" }
        suite.expect(tester.liveTranscript == "testing Vorssaint",
                     "live interim transcript applies dictionary and publishes in real time")

        now = 52.5
        for entry in timers { entry.action() }
        suite.expect(tester.elapsed == 2.5, "transcription tester tracks recording elapsed time")

        tester.stop()
        spinUntil { if case .result = tester.phase { return true }; return false }
        suite.expect(tester.phase == .result("hello Vorssaint") && live.stops == 1 && tester.liveTranscript == nil,
                     "transcription tester stops live preview, transcribes raw speech and applies dictionary")

        // Silence / nothing recognized maps to empty result ("No speech recognized. Try again.")
        audio = DictationAudio(samples: [Float](repeating: 0, count: 16_000))
        tester.start()
        spinUntil { tester.phase == .recording }
        tester.stop()
        spinUntil { tester.phase == .result("") }
        suite.expect(tester.phase == .result(""), "silent recording produces empty transcript result")

        audio = DictationAudio(samples: [Float](repeating: 0.2, count: 16_000))
        engine.transcript = .failure(DictationError.nothingRecognized)
        tester.start()
        spinUntil { tester.phase == .recording }
        tester.stop()
        spinUntil { tester.phase == .result("") }
        suite.expect(tester.phase == .result(""), "nothingRecognized maps to empty transcript result")

        // Error paths: no model selected, speech permission denied, mic permission denied
        engine = FakeEngine(.whisper, nil)
        engine.avail = .unsupported(.noModelSelected)
        prefs.engine = .whisper
        tester.start()
        spinUntil { tester.phase == .failed(.noModelSelected) }
        suite.expect(tester.phase == .failed(.noModelSelected),
                     "local model engine with no model selected reports noModelSelected")

        engine = FakeEngine(.apple, nil)
        engine.prepareError = DictationError.speechPermissionDenied
        prefs.engine = .apple
        tester.start()
        spinUntil { tester.phase == .failed(.speechPermissionDenied) }
        suite.expect(tester.phase == .failed(.speechPermissionDenied) && speechDenied == 1,
                     "speech permission failure reports error and refreshes speech permission")

        engine = FakeEngine(.apple, nil)
        recorderError = DictationError.microphonePermissionDenied
        tester.start()
        spinUntil { tester.phase == .failed(.microphonePermissionDenied) }
        suite.expect(tester.phase == .failed(.microphonePermissionDenied) && micDenied == 1,
                     "mic permission failure reports error and refreshes microphone permission")
        recorderError = nil

        audio = DictationAudio(samples: [Float](repeating: 0.2, count: 1_000)) // < 0.3s
        tester.start()
        spinUntil { tester.phase == .recording }
        tester.stop()
        spinUntil { tester.phase == .result("hello world") }
        suite.expect(tester.phase == .result("hello world"), "very short recordings reach the transcription engine")

        // Cancellation mid-transcription ignores late result
        audio = DictationAudio(samples: [Float](repeating: 0.2, count: 16_000))
        engine = FakeEngine(.apple, nil)
        engine.holdsTranscribe = true
        engine.transcript = .success("late result")
        tester.start()
        spinUntil { tester.phase == .recording }
        tester.stop()
        spinUntil { tester.phase == .transcribing && engine.transCont != nil }
        tester.cancel()
        engine.transCont?.resume()
        spinUntil({ false }, for: 0.05)
        suite.expect(tester.phase == .idle, "cancelling during transcription drops late engine output")

        buildsRecorder = false
        tester.start()
        suite.expect(tester.phase == .failed(.noInputDevice), "missing input device fails immediately")
    }
}
