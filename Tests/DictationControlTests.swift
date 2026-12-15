// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Combine
import Foundation

enum DictationControlTests {
    static func run(_ suite: TestSuite) {
        triggerInterpreter(suite)
        MainActor.assumeIsolated { sessionPipeline(suite) }
        hudAndStrings(suite)
        settingsSupport(suite)
        MainActor.assumeIsolated { settingsViewModel(suite) }
    }

    // MARK: - Trigger interpreter

    private static func triggerInterpreter(_ suite: TestSuite) {
        let t = DictationActivationMode.holdThreshold

        var tap = DictationTriggerInterpreter(activationMode: .holdOrTap)
        suite.expect(tap.handle(.keyDown(at: 10)) == .start(.pending)
                     && tap.handle(.keyDown(at: 10.05)) == .none
                     && tap.handle(.keyUp(at: 10 + t / 2)) == .resolve(.toggle)
                     && tap.handle(.tick(at: 11)) == .none
                     && tap.handle(.keyDown(at: 14)) == .stop && !tap.isRecording
                     && tap.handle(.keyUp(at: 14.1)) == .none,
                     "holdOrTap latches on short press and stops on next press")

        var hold = DictationTriggerInterpreter(activationMode: .holdOrTap)
        suite.expect(hold.handle(.keyDown(at: 0)) == .start(.pending)
                     && hold.handle(.tick(at: t - 0.01)) == .none
                     && hold.handle(.tick(at: t)) == .resolve(.hold)
                     && hold.handle(.keyUp(at: 2)) == .stop,
                     "holdOrTap resolves to push-to-talk after threshold and stops on release")

        var late = DictationTriggerInterpreter(activationMode: .holdOrTap)
        _ = late.handle(.keyDown(at: 0))
        suite.expect(late.handle(.keyUp(at: t + 0.2)) == .stop, "late release stops even without tick")

        var holdOnly = DictationTriggerInterpreter(activationMode: .holdOnly)
        suite.expect(holdOnly.handle(.keyDown(at: 0)) == .start(.hold) && holdOnly.handle(.keyUp(at: 1)) == .stop
                     && holdOnly.handle(.keyDown(at: 5)) == .start(.hold) && holdOnly.handle(.keyUp(at: 5.05)) == .cancel,
                     "holdOnly stops on hold and cancels accidental short tap")

        var tapOnly = DictationTriggerInterpreter(activationMode: .tapOnly)
        suite.expect(tapOnly.handle(.keyDown(at: 0)) == .start(.toggle)
                     && tapOnly.handle(.keyUp(at: 3)) == .none && tapOnly.handle(.keyDown(at: 4)) == .stop,
                     "tapOnly toggles regardless of hold length")

        var esc = DictationTriggerInterpreter(activationMode: .holdOrTap)
        _ = esc.handle(.keyDown(at: 0))
        suite.expect(esc.handle(.escape) == .cancel && esc.handle(.keyUp(at: 0.5)) == .none
                     && esc.handle(.keyDown(at: 1), canStart: false) == .none,
                     "escape cancels and busy blocks new starts")

        var reset = DictationTriggerInterpreter(activationMode: .holdOrTap)
        _ = reset.handle(.keyDown(at: 0))
        reset.reset()
        suite.expect(reset.isKeyDown && reset.handle(.keyUp(at: 1)) == .none, "reset preserves physical key state")
        _ = reset.handle(.keyDown(at: 2))
        reset.releaseKey()
        suite.expect(!reset.isKeyDown && reset.handle(.keyDown(at: 3)) == .start(.pending), "releaseKey clears key state")
    }

    // MARK: - Session doubles & harness

    private final class FakeRecorder: DictationAudioRecording {
        var audio: DictationAudio, startError: Error?
        var startCount = 0, stopCount = 0, cancelCount = 0, maxDuration: TimeInterval?
        var onLevel: (@Sendable (Float) -> Void)?, onEnded: (@Sendable () -> Void)?
        init(_ audio: DictationAudio) { self.audio = audio }
        func start(maxDuration: TimeInterval, levelHandler: @escaping @Sendable (Float) -> Void,
                   endedHandler: @escaping @Sendable () -> Void) async throws {
            startCount += 1; self.maxDuration = maxDuration
            if let startError { throw startError }
            onLevel = levelHandler; onEnded = endedHandler
        }
        func stop() async throws -> DictationAudio { stopCount += 1; return audio }
        func cancel() { cancelCount += 1 }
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
        func unload() { unloadCount += 1 }
    }

    private final class FakeCorrector: DictationTextCorrector {
        var avail: DictationCorrectorAvailability = .available
        var result: Result<String, Error> = .success("Hello, world.")
        var inputs: [String] = [], appNames: [String?] = [], prewarms: [(DictationLanguage, String?)] = []
        func availability() -> DictationCorrectorAvailability { avail }
        func correct(_ text: String, language: DictationLanguage, appName: String?) async throws -> String {
            inputs.append(text); appNames.append(appName); return try result.get()
        }
        func prewarm(language: DictationLanguage, appName: String?) { prewarms.append((language, appName)) }
    }

    @MainActor
    private final class Harness {
        var now: TimeInterval = 0
        private var jobs: [(id: Int, delay: TimeInterval, action: @MainActor () -> Void)] = []
        private var nextJobID = 0
        var audio = DictationAudio(samples: [Float](repeating: 0.2, count: 16_000))
        var recorderError: Error?, insertError: DictationError?
        var buildsRecorder = true, buildsEngine = true, buildsCorrector = true
        var mic: DictationAuthorization = .granted, ax = true, secure = false
        var micReqs = 0, axReqs = 0, correctorBuilds = 0, escapeArmed = false
        var texts: [String] = [], phases: [DictationPhase] = [], levels: [Float] = [], cues: [DictationSoundCue] = []
        var recorders: [FakeRecorder] = [], engines: [FakeEngine] = []
        let corrector = FakeCorrector()
        var configureEngine: (FakeEngine) -> Void = { _ in }
        var session: DictationSession!

        nonisolated static let defaultPrefs = DictationPreferences(
            isEnabled: true, engine: .apple, whisperModelID: nil, language: DictationLanguage(identifier: "it"),
            correctionEnabled: false, activationMode: .holdOrTap, playsSounds: true, maxRecordingDuration: 60)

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
                insertText: { [unowned self] text in if let err = self.insertError { throw err }; self.texts.append(text) },
                microphoneAuthorization: { [unowned self] in self.mic },
                requestMicrophone: { [unowned self] in self.micReqs += 1 },
                isAccessibilityTrusted: { [unowned self] in self.ax },
                requestAccessibility: { [unowned self] in self.axReqs += 1 },
                isSecureInputActive: { [unowned self] in self.secure },
                showPhase: { [unowned self] in self.phases.append($0) },
                showInputLevel: { [unowned self] in self.levels.append($0) },
                playSound: { [unowned self] in self.cues.append($0) },
                now: { [unowned self] in self.now },
                schedule: { [unowned self] delay, action in
                    self.nextJobID += 1; let id = self.nextJobID
                    self.jobs.append((id, delay, action))
                    return { [weak self] in self?.jobs.removeAll { $0.id == id } }
                },
                setEscapeArmed: { [unowned self] in self.escapeArmed = $0 },
                frontmostAppName: { "Notes" }))
        }

        func isPending(_ delay: TimeInterval) -> Bool { jobs.contains { $0.delay == delay } }
        @discardableResult func fire(_ delay: TimeInterval) -> Bool {
            guard let i = jobs.firstIndex(where: { $0.delay == delay }) else { return false }
            jobs.remove(at: i).action(); return true
        }
        func press(_ t: TimeInterval) { now = t; session.handle(.keyDown(at: t)) }
        func release(_ t: TimeInterval) { now = t; session.handle(.keyUp(at: t)) }
        func tapTwice() { press(0); release(0.1); settle(); press(2); release(2.1) }
        func settle(until done: () -> Bool = { false }, timeout: TimeInterval = 0.15) {
            let end = Date().addingTimeInterval(done() ? 0 : timeout)
            while !done(), Date() < end { RunLoop.current.run(until: Date().addingTimeInterval(0.002)) }
        }
        func settleIdle() { settle(until: { !self.session.phase.isBusy }, timeout: 2) }
    }

    @MainActor
    private static func sessionPipeline(_ suite: TestSuite) {
        // Successful tap flow, levels, HUD phases, idle unload and engine reuse
        let h = Harness()
        h.press(0); h.release(0.1)
        h.settle(until: { h.recorders.last?.startCount == 1 })
        h.recorders.last?.onLevel?(0.4); h.recorders.last?.onLevel?(3)
        h.press(2); h.release(2.1); h.settleIdle()
        suite.expect(h.texts == ["hello world"] && h.session.phase == .idle && !h.escapeArmed
                     && h.phases == [.recording(.pending), .recording(.toggle), .transcribing, .inserting, .idle]
                     && h.levels == [0.4, 1] && h.cues == [.start, .stop]
                     && h.engines.last?.lastLanguage == DictationLanguage(identifier: "it")
                     && h.fire(DictationSession.engineIdleUnloadDelay) && h.engines.last?.unloadCount == 1,
                     "tap dictation records, streams clamped levels, inserts text and schedules idle unload")

        // Hold & quiet mode
        var quietPrefs = Harness.defaultPrefs; quietPrefs.playsSounds = false
        let hold = Harness(quietPrefs)
        hold.press(0); hold.now = DictationActivationMode.holdThreshold; hold.fire(DictationActivationMode.holdThreshold)
        suite.expect(hold.session.phase == .recording(.hold), "hold threshold transitions to push-to-talk")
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

        // Failures: short audio, silence, empty transcript, secure input on insert, mic open error
        let short = Harness(); short.audio = DictationAudio(samples: [Float](repeating: 0.2, count: 1_600))
        short.tapTwice(); short.settleIdle()
        suite.expect(short.session.phase == .failed(.audioTooShort) && short.engines.last?.transcribeCount == 0
                     && short.fire(DictationSession.errorDisplayDuration) && short.session.phase == .idle,
                     "short audio fails before engine and error auto-hides")
        let silent = Harness(); silent.audio = DictationAudio(samples: [Float](repeating: 0, count: 16_000))
        silent.tapTwice(); silent.settleIdle()
        suite.expect(silent.session.phase == .failed(.nothingRecognized) && silent.engines.last?.transcribeCount == 0,
                     "silence fails before engine")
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

        // Time limit, engine switch, shutdown & residency
        let lim = Harness(); lim.press(0); lim.settle(until: { lim.recorders.last?.startCount == 1 })
        lim.fire(60); lim.settleIdle()
        suite.expect(lim.texts == ["hello world"], "max duration triggers transcription")
        var sw = Harness.defaultPrefs; sw.engine = .whisper; sw.whisperModelID = "base"
        lim.session.apply(sw)
        suite.expect(lim.engines.first?.unloadCount == 1 && !lim.session.hasEngine, "engine change unloads previous engine")
        suite.expect(DictationWhisperModelResidency.change(from: nil, to: "base", isLaunch: true) == .keep
                     && DictationWhisperModelResidency.change(from: nil, to: "base", isLaunch: false) == .load
                     && DictationWhisperModelResidency.change(from: "base", to: nil, isLaunch: false) == .release,
                     "Whisper model residency loads on selection change, skips launch, releases on clear")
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
            .noModelSelected, .modelMissing, .speechModelNotInstalled, .engineUnavailable, .audioTooShort,
            .nothingRecognized, .secureInputActive, .insertionFailed,
        ]
        for lang in AppLanguage.allCases {
            let cs = FeatureStrings.dictationControl(lang)
            let msgs = errors.map(cs.message(for:))
            suite.expect(Set(msgs).count == errors.count && !msgs.contains("") && cs.message(for: .underlying("secret")) == cs.errorGeneric,
                         "control error messages are distinct and hide diagnostics in \(lang)")
            let ds = FeatureStrings.dictation(lang)
            let vals = Mirror(reflecting: ds).children.compactMap { $0.value as? String }
            suite.expect(!vals.isEmpty && vals.allSatisfy { !$0.isEmpty && !$0.contains("\u{2014}") && !$0.contains("...") },
                         "dictation settings strings are filled and formatted cleanly in \(lang)")
        }

        var hist = DictationLevelHistory(count: 3)
        hist.append(0.5); hist.append(2); hist.append(.nan); hist.append(-1)
        suite.expect(hist.bars == [1, 0, 0], "HUD level history clamps and scrolls")
        hist.reset()
        suite.expect(hist.bars == [0, 0, 0], "HUD level history resets")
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

        let catalog = [WhisperModelCatalog.model(id: "tiny")!, WhisperModelCatalog.model(id: "base.en")!, WhisperModelCatalog.model(id: "large-v3")!]
        suite.expect(S.meterLevel(rank: 1, worstRank: 10) == 5 && S.meterLevel(rank: 10, worstRank: 10) == 1
                     && S.compatibilityBadgeText(.recommended, strings: en) == en.badgeRecommended
                     && S.compatibilityBadgeText(.compatible, strings: en) == en.badgeWorks
                     && S.compatibilityReasonText(.incompatible(.insufficientMemory(requiredBytes: 3_900_000_000, physicalBytes: 8_589_934_592)), strings: en) != nil
                     && S.compatibilityReasonText(.compatible, strings: en) == nil
                     && S.storeErrorText(.checksumMismatch, strings: en) == en.downloadVerificationFailed
                     && S.storeErrorText(.httpStatus(500), strings: en) == en.downloadFailed,
                     "model badges, compatibility reasons, store errors and ratings map cleanly")

        suite.expect(S.whisperPrompt(selectedID: nil, installedIDs: []) == .downloadOne
                     && S.whisperPrompt(selectedID: nil, installedIDs: ["tiny"]) == .chooseOne
                     && S.whisperPrompt(selectedID: "large", installedIDs: ["tiny"]) == .selectedMissing
                     && S.whisperPrompt(selectedID: "tiny", installedIDs: ["tiny"]) == .none,
                     "Whisper section prompts match installed/selected state")

        let appleLangs = S.languageOptions(engine: .apple, appleLocaleIdentifiers: ["it-IT", "en-US"],
                                           current: DictationLanguage(identifier: "fr-CA"), strings: en, language: .enUS)
        suite.expect(appleLangs.map(\.id).sorted() == ["auto", "en", "fr-CA", "it"]
                     && S.languageNoteShowsEnglishOnly(engine: .whisper, selectedModel: catalog[1], language: DictationLanguage(identifier: "it"))
                     && !S.languageNoteShowsEnglishOnly(engine: .whisper, selectedModel: catalog[1], language: DictationLanguage(identifier: "en-GB")),
                     "language options filter for Apple, keep saved choice and warn for English-only Whisper models")

        suite.expect(S.correctorExplanation(.available, strings: en) == nil
                     && S.correctorExplanation(.appleIntelligenceDisabled, strings: en) != nil
                     && S.maxDurationOptions(current: 90).contains(90)
                     && S.maxDurationOptions(current: 100_000).last == DictationPreferences.maxRecordingSecondsRange.upperBound
                     && S.durationText(seconds: 120, language: .enUS).contains("2")
                     && S.percentText(0.425, language: .enUS).contains("42"),
                     "correction explanation, recording limits and formatters work")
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
}
