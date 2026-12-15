// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// The live side of Dictation: the shortcut interpreter, the session pipeline
/// driven through doubles, the HUD decisions and the control strings.
enum DictationControlTests {
    static func run(_ suite: TestSuite) {
        DictationTriggerInterpreterTests.run(suite)
        MainActor.assumeIsolated { DictationSessionTests.run(suite) }
        DictationHUDSupportTests.run(suite)
        DictationControlStringsTests.run(suite)
    }
}

// MARK: - Interpreter

enum DictationTriggerInterpreterTests {
    static func run(_ suite: TestSuite) {
        let threshold = DictationActivationMode.holdThreshold

        // Hold or tap
        var tap = DictationTriggerInterpreter(activationMode: .holdOrTap)
        suite.expect(tap.handle(.keyDown(at: 10)) == .start(.pending), "hold or tap starts undecided")
        suite.expect(tap.handle(.keyDown(at: 10.05)) == .none && tap.handle(.keyDown(at: 10.1)) == .none,
                     "key repeat while held is not a second press")
        suite.expect(tap.handle(.keyUp(at: 10 + threshold / 2)) == .resolve(.toggle),
                     "a release before the threshold latches the recording")
        suite.expect(tap.handle(.tick(at: 11)) == .none, "the hold timer does nothing to a latched recording")
        suite.expect(tap.handle(.keyDown(at: 14)) == .stop && !tap.isRecording,
                     "the next press ends a latched recording")
        suite.expect(tap.handle(.keyUp(at: 14.1)) == .none,
                     "the release of the stopping press is ignored")
        suite.expect(tap.handle(.keyDown(at: 20)) == .start(.pending), "a later press starts again")

        var veryShort = DictationTriggerInterpreter(activationMode: .holdOrTap)
        _ = veryShort.handle(.keyDown(at: 0))
        suite.expect(veryShort.handle(.keyUp(at: 0.001)) == .resolve(.toggle)
                     && veryShort.recording == .toggle,
                     "even a very short tap latches rather than throwing the press away")

        var hold = DictationTriggerInterpreter(activationMode: .holdOrTap)
        _ = hold.handle(.keyDown(at: 0))
        suite.expect(hold.handle(.tick(at: threshold - 0.01)) == .none,
                     "an early timer fire does not decide a hold")
        suite.expect(hold.handle(.tick(at: threshold)) == .resolve(.hold) && hold.recording == .hold,
                     "holding past the threshold resolves to push to talk")
        suite.expect(hold.handle(.keyUp(at: 2)) == .stop && !hold.isRecording,
                     "letting go of a hold ends the recording")

        var lateRelease = DictationTriggerInterpreter(activationMode: .holdOrTap)
        _ = lateRelease.handle(.keyDown(at: 0))
        suite.expect(lateRelease.handle(.keyUp(at: threshold + 0.2)) == .stop,
                     "a release after the threshold stops even when the timer never fired")

        var givenBack = DictationTriggerInterpreter(activationMode: .holdOrTap)
        _ = givenBack.handle(.keyDown(at: 0))
        _ = givenBack.handle(.tick(at: 1))
        givenBack.releaseKey()
        suite.expect(!givenBack.isRecording && !givenBack.isKeyDown
                     && givenBack.handle(.keyDown(at: 3)) == .start(.pending),
                     "after the shortcut is given back, the next press starts fresh")

        // Hold only
        var holdOnly = DictationTriggerInterpreter(activationMode: .holdOnly)
        suite.expect(holdOnly.handle(.keyDown(at: 0)) == .start(.hold), "hold only starts as push to talk")
        suite.expect(holdOnly.handle(.keyUp(at: 1)) == .stop, "hold only stops on release")
        _ = holdOnly.handle(.keyDown(at: 5))
        suite.expect(holdOnly.handle(.keyUp(at: 5.05)) == .cancel,
                     "a slip of the finger in hold only is thrown away instead of typed")

        // Tap only
        var tapOnly = DictationTriggerInterpreter(activationMode: .tapOnly)
        suite.expect(tapOnly.handle(.keyDown(at: 0)) == .start(.toggle), "tap only latches at once")
        suite.expect(tapOnly.handle(.keyUp(at: 3)) == .none, "tap only ignores how long the key was held")
        suite.expect(tapOnly.handle(.tick(at: 3)) == .none, "tap only never becomes a hold")
        suite.expect(tapOnly.handle(.keyDown(at: 4)) == .stop, "tap only stops on the next press")

        // Escape
        var escaped = DictationTriggerInterpreter(activationMode: .holdOrTap)
        suite.expect(escaped.handle(.escape) == .none, "escape does nothing while idle")
        _ = escaped.handle(.keyDown(at: 0))
        suite.expect(escaped.handle(.escape) == .cancel && !escaped.isRecording, "escape cancels a recording")
        suite.expect(escaped.handle(.keyUp(at: 0.5)) == .none,
                     "the release after an escape is not taken for a stop")
        suite.expect(escaped.handle(.keyDown(at: 1)) == .start(.pending), "the next press starts normally")

        // Busy
        var busy = DictationTriggerInterpreter(activationMode: .holdOrTap)
        suite.expect(busy.handle(.keyDown(at: 0), canStart: false) == .none,
                     "a press while the last dictation is processed starts nothing")
        suite.expect(busy.handle(.keyUp(at: 0.1), canStart: false) == .none, "and its release does nothing")
        suite.expect(busy.handle(.keyDown(at: 1)) == .start(.pending), "a press after processing starts")

        // Mode changes mid-recording
        var switched = DictationTriggerInterpreter(activationMode: .holdOrTap)
        _ = switched.handle(.keyDown(at: 0))
        switched.activationMode = .tapOnly
        suite.expect(switched.handle(.keyUp(at: 0.1)) == .resolve(.toggle),
                     "a recording keeps the way it started when the mode changes")
        suite.expect(switched.handle(.keyDown(at: 1)) == .stop, "and ends the way it was latched")
        suite.expect(switched.handle(.keyUp(at: 1.1)) == .none
                     && switched.handle(.keyDown(at: 2)) == .start(.toggle),
                     "the next recording follows the new mode")

        var holdThenHoldOnly = DictationTriggerInterpreter(activationMode: .holdOrTap)
        _ = holdThenHoldOnly.handle(.keyDown(at: 0))
        _ = holdThenHoldOnly.handle(.tick(at: 1))
        holdThenHoldOnly.activationMode = .holdOnly
        suite.expect(holdThenHoldOnly.handle(.keyUp(at: 2)) == .stop,
                     "a hold that switched to hold only still stops on release")

        // Reset keeps the key state
        var limited = DictationTriggerInterpreter(activationMode: .holdOrTap)
        _ = limited.handle(.keyDown(at: 0))
        _ = limited.handle(.tick(at: 1))
        limited.reset()
        suite.expect(limited.isKeyDown && limited.handle(.keyUp(at: 200)) == .none,
                     "the release after a time limit does not count as anything")
        suite.expect(limited.handle(.keyDown(at: 201)) == .start(.pending), "and the next press starts")
    }
}

// MARK: - Session doubles

final class DictationFakeRecorder: DictationAudioRecording {
    var audio: DictationAudio
    var startError: Error?
    var stopError: Error?
    private(set) var startCount = 0
    private(set) var stopCount = 0
    private(set) var cancelCount = 0
    private(set) var maxDuration: TimeInterval?
    private var levelHandler: (@Sendable (Float) -> Void)?
    private var endedHandler: (@Sendable () -> Void)?

    init(audio: DictationAudio) {
        self.audio = audio
    }

    func start(maxDuration: TimeInterval,
               levelHandler: @escaping @Sendable (Float) -> Void,
               endedHandler: @escaping @Sendable () -> Void) async throws {
        startCount += 1
        self.maxDuration = maxDuration
        if let startError { throw startError }
        self.levelHandler = levelHandler
        self.endedHandler = endedHandler
    }

    func stop() async throws -> DictationAudio {
        stopCount += 1
        if let stopError { throw stopError }
        return audio
    }

    func cancel() {
        cancelCount += 1
    }

    func sendLevel(_ level: Float) { levelHandler?(level) }
    func endOnItsOwn() { endedHandler?() }
}

final class DictationFakeEngine: DictationEngine {
    let kind: DictationEngineKind
    let modelID: String?
    var availabilityValue: DictationEngineAvailability = .available
    var knownAvailabilityValue: DictationEngineAvailability?
    var prepareError: Error?
    var transcript: Result<String, Error> = .success("hello world")
    var holdsTranscription = false
    /// `prepare` waits for `finishPreparing()`, like a model read from disk.
    var holdsPreparation = false
    private(set) var prepareCount = 0
    private(set) var availabilityCount = 0
    private(set) var transcribeCount = 0
    private(set) var unloadCount = 0
    private(set) var lastLanguage: DictationLanguage?
    private var waiting: CheckedContinuation<Void, Never>?
    private var preparing: CheckedContinuation<Void, Never>?

    init(kind: DictationEngineKind, modelID: String?) {
        self.kind = kind
        self.modelID = modelID
    }

    var isWaiting: Bool { waiting != nil }
    var isPreparing: Bool { preparing != nil }

    func availability() async -> DictationEngineAvailability {
        availabilityCount += 1
        return availabilityValue
    }

    func knownAvailability() -> DictationEngineAvailability? { knownAvailabilityValue }

    func prepare() async throws {
        prepareCount += 1
        if holdsPreparation {
            await withCheckedContinuation { preparing = $0 }
        }
        if let prepareError { throw prepareError }
    }

    func finishPreparing() {
        let continuation = preparing
        preparing = nil
        continuation?.resume()
    }

    func transcribe(_ audio: DictationAudio, language: DictationLanguage) async throws -> String {
        transcribeCount += 1
        lastLanguage = language
        if holdsTranscription {
            await withCheckedContinuation { waiting = $0 }
        }
        return try transcript.get()
    }

    func release() {
        let continuation = waiting
        waiting = nil
        continuation?.resume()
    }

    func unload() {
        unloadCount += 1
    }
}

final class DictationFakeCorrector: DictationTextCorrector {
    var availabilityValue: DictationCorrectorAvailability = .available
    var result: Result<String, Error> = .success("Hello, world.")
    private(set) var inputs: [String] = []
    private(set) var appNames: [String?] = []
    private(set) var prewarms: [(language: DictationLanguage, appName: String?)] = []

    func availability() -> DictationCorrectorAvailability { availabilityValue }

    func correct(_ text: String, language: DictationLanguage, appName: String?) async throws -> String {
        inputs.append(text)
        appNames.append(appName)
        return try result.get()
    }

    func prewarm(language: DictationLanguage, appName: String?) {
        prewarms.append((language, appName))
    }
}

@MainActor
final class DictationFakeInserter: DictationTextInserting {
    var error: DictationError?
    private(set) var texts: [String] = []

    func insert(_ text: String) async throws {
        if let error { throw error }
        texts.append(text)
    }
}

@MainActor
final class DictationFakePermissions: DictationPermissionChecking {
    var microphone: DictationAuthorization = .granted
    var accessibility = true
    var secureInput = false
    private(set) var microphoneRequests = 0
    private(set) var accessibilityRequests = 0

    func microphoneAuthorization() -> DictationAuthorization { microphone }
    func requestMicrophone() { microphoneRequests += 1 }
    func isAccessibilityTrusted() -> Bool { accessibility }
    func requestAccessibility() { accessibilityRequests += 1 }
    func isSecureInputActive() -> Bool { secureInput }
}

@MainActor
final class DictationFakeFeedback: DictationFeedback {
    private(set) var phases: [DictationPhase] = []
    private(set) var levels: [Float] = []
    private(set) var cues: [DictationSoundCue] = []

    func show(_ phase: DictationPhase) { phases.append(phase) }
    func showInputLevel(_ level: Float) { levels.append(level) }
    func play(_ cue: DictationSoundCue) { cues.append(cue) }
}

/// Timers that fire only when a test says so.
final class DictationFakeClock {
    private struct Job {
        let id: Int
        let delay: TimeInterval
        let action: @MainActor () -> Void
    }

    var now: TimeInterval = 0
    private var jobs: [Job] = []
    private var nextID = 0

    func schedule(_ delay: TimeInterval, _ action: @escaping @MainActor () -> Void) -> () -> Void {
        nextID += 1
        let id = nextID
        jobs.append(Job(id: id, delay: delay, action: action))
        return { [weak self] in self?.jobs.removeAll { $0.id == id } }
    }

    func isPending(_ delay: TimeInterval) -> Bool {
        jobs.contains { $0.delay == delay }
    }

    /// Runs the oldest pending job with this delay. False when there is none.
    @MainActor
    @discardableResult
    func fire(_ delay: TimeInterval) -> Bool {
        guard let index = jobs.firstIndex(where: { $0.delay == delay }) else { return false }
        let job = jobs.remove(at: index)
        job.action()
        return true
    }
}

@MainActor
final class DictationSessionHarness {
    let clock = DictationFakeClock()
    let inserter = DictationFakeInserter()
    let permissions = DictationFakePermissions()
    let feedback = DictationFakeFeedback()
    let corrector = DictationFakeCorrector()

    /// Applied to every recorder and engine as it is made.
    var audio = DictationAudio(samples: [Float](repeating: 0.2, count: 16_000))
    var recorderStartError: Error?
    var buildsRecorder = true
    var buildsEngine = true
    var buildsCorrector = true
    var frontmostAppName: String? = "Notes"
    var configureEngine: (DictationFakeEngine) -> Void = { _ in }

    private(set) var recorders: [DictationFakeRecorder] = []
    private(set) var engines: [DictationFakeEngine] = []
    private(set) var correctorBuilds = 0
    private(set) var escapeArmed = false
    private(set) var session: DictationSession!

    nonisolated static let preferences = DictationPreferences(
        isEnabled: true, engine: .apple, whisperModelID: nil, language: DictationLanguage(identifier: "it"),
        correctionEnabled: false, activationMode: .holdOrTap, playsSounds: true,
        maxRecordingDuration: 60)

    init(preferences: DictationPreferences = DictationSessionHarness.preferences) {
        let clock = clock
        let components = DictationControllerComponents(
            makeRecorder: { [unowned self] in
                guard self.buildsRecorder else { return nil }
                let recorder = DictationFakeRecorder(audio: self.audio)
                recorder.startError = self.recorderStartError
                self.recorders.append(recorder)
                return recorder
            },
            makeEngine: { [unowned self] kind, preferences in
                guard self.buildsEngine else { return nil }
                let engine = DictationFakeEngine(kind: kind, modelID: preferences.whisperModelID)
                self.configureEngine(engine)
                self.engines.append(engine)
                return engine
            },
            makeCorrector: { [unowned self] in
                self.correctorBuilds += 1
                return self.buildsCorrector ? self.corrector : nil
            })
        let environment = DictationSession.Environment(
            components: components,
            inserter: inserter,
            permissions: permissions,
            feedback: feedback,
            now: { clock.now },
            schedule: { clock.schedule($0, $1) },
            setEscapeArmed: { [unowned self] in self.escapeArmed = $0 },
            frontmostAppName: { [unowned self] in self.frontmostAppName })
        session = DictationSession(preferences: preferences, environment: environment)
    }

    var recorder: DictationFakeRecorder? { recorders.last }
    var engine: DictationFakeEngine? { engines.last }
    var phase: DictationPhase { session.phase }

    func press(at time: TimeInterval) {
        clock.now = time
        session.handle(.keyDown(at: time))
    }

    func release(at time: TimeInterval) {
        clock.now = time
        session.handle(.keyUp(at: time))
    }

    /// A tap that latches, then a second tap that ends the recording.
    func tapTwice() {
        press(at: 0)
        release(at: 0.1)
        settle()
        press(at: 2)
        release(at: 2.1)
    }

    /// Lets the session's tasks run until `done` or a timeout.
    func settle(until done: () -> Bool = { false }, timeout: TimeInterval = 0.15) {
        let deadline = Date().addingTimeInterval(done() ? 0 : timeout)
        while !done(), Date() < deadline {
            RunLoop.current.run(until: Date().addingTimeInterval(0.002))
        }
    }

    func settleIdle() {
        settle(until: { !self.session.phase.isBusy }, timeout: 2)
    }
}

// MARK: - Session

@MainActor
enum DictationSessionTests {
    static func run(_ suite: TestSuite) {
        successfulTap(suite)
        successfulHold(suite)
        correction(suite)
        failures(suite)
        refusedStarts(suite)
        cancellation(suite)
        limits(suite)
        engines(suite)
        slowEngine(suite)
    }

    private static func successfulTap(_ suite: TestSuite) {
        let harness = DictationSessionHarness()
        harness.press(at: 0)
        suite.expect(harness.phase == .recording(.pending) && harness.escapeArmed
                     && harness.feedback.cues == [.start],
                     "a press starts recording at once, arms Escape and plays the start sound")
        suite.expect(harness.clock.isPending(DictationActivationMode.holdThreshold)
                     && harness.clock.isPending(60),
                     "the hold threshold and the time limit are both timed")
        harness.release(at: 0.1)
        suite.expect(harness.phase == .recording(.toggle)
                     && !harness.clock.isPending(DictationActivationMode.holdThreshold),
                     "a quick release latches the recording and drops the hold timer")
        harness.settle(until: { harness.recorder?.startCount == 1 })
        suite.expect(harness.recorder?.maxDuration == 60, "the recorder is told the time limit")
        harness.recorder?.sendLevel(0.4)
        harness.recorder?.sendLevel(3)
        harness.settle(until: { harness.feedback.levels.count == 2 })
        suite.expect(harness.feedback.levels == [0.4, 1], "the meter level reaches the HUD, clamped")

        harness.press(at: 2)
        suite.expect(harness.phase == .transcribing && harness.feedback.cues == [.start, .stop],
                     "the second press ends the recording")
        harness.release(at: 2.1)
        harness.settleIdle()
        suite.expect(harness.inserter.texts == ["hello world"] && harness.phase == .idle,
                     "the transcript is inserted and the session goes idle")
        suite.expect(harness.feedback.phases == [.recording(.pending), .recording(.toggle),
                                                 .transcribing, .inserting, .idle],
                     "the HUD follows every phase in order")
        suite.expect(!harness.escapeArmed, "Escape goes back to apps once the dictation ends")
        suite.expect(harness.engine?.lastLanguage == DictationLanguage(identifier: "it")
                     && harness.engine?.prepareCount == 1 && harness.recorder?.stopCount == 1,
                     "the engine is prepared while recording and gets the chosen language")
        suite.expect(harness.clock.isPending(DictationSession.engineIdleUnloadDelay),
                     "an unused engine is released later")
        harness.clock.fire(DictationSession.engineIdleUnloadDelay)
        suite.expect(harness.engine?.unloadCount == 1, "the idle engine unloads its model")

        harness.tapTwice()
        harness.settleIdle()
        suite.expect(harness.engines.count == 1 && harness.recorders.count == 2
                     && harness.inserter.texts.count == 2,
                     "the next dictation reuses the engine with a new recorder")
    }

    private static func successfulHold(_ suite: TestSuite) {
        let harness = DictationSessionHarness()
        harness.press(at: 0)
        harness.clock.now = DictationActivationMode.holdThreshold
        harness.clock.fire(DictationActivationMode.holdThreshold)
        suite.expect(harness.phase == .recording(.hold), "holding past the threshold shows push to talk")
        harness.release(at: 1.5)
        harness.settleIdle()
        suite.expect(harness.inserter.texts == ["hello world"], "letting go of a hold inserts the text")

        var quiet = DictationSessionHarness.preferences
        quiet.playsSounds = false
        let silent = DictationSessionHarness(preferences: quiet)
        silent.tapTwice()
        silent.settleIdle()
        suite.expect(silent.feedback.cues.isEmpty && silent.inserter.texts.count == 1,
                     "no sounds play when they are switched off")
    }

    private static func correction(_ suite: TestSuite) {
        var preferences = DictationSessionHarness.preferences
        preferences.correctionEnabled = true

        let corrected = DictationSessionHarness(preferences: preferences)
        corrected.tapTwice()
        corrected.settleIdle()
        suite.expect(corrected.inserter.texts == ["Hello, world."]
                     && corrected.corrector.inputs == ["hello world"],
                     "the corrected transcript is inserted")
        suite.expect(corrected.feedback.phases.contains(.correcting), "the HUD shows the correction pass")
        suite.expect(corrected.corrector.prewarms.count == 1
                     && corrected.corrector.prewarms.first?.language == DictationLanguage(identifier: "it")
                     && corrected.corrector.prewarms.first?.appName == "Notes"
                     && corrected.corrector.appNames == ["Notes"],
                     "the correction model warms up when recording starts, for the app the text goes to")

        let failing = DictationSessionHarness(preferences: preferences)
        failing.corrector.result = .failure(DictationError.underlying("model busy"))
        failing.tapTwice()
        failing.settleIdle()
        suite.expect(failing.inserter.texts == ["hello world"] && failing.phase == .idle,
                     "a failed correction falls back to the raw transcript")

        let blank = DictationSessionHarness(preferences: preferences)
        blank.corrector.result = .success("  \n")
        blank.tapTwice()
        blank.settleIdle()
        suite.expect(blank.inserter.texts == ["hello world"], "an empty correction keeps the raw transcript")

        let unavailable = DictationSessionHarness(preferences: preferences)
        unavailable.corrector.availabilityValue = .appleIntelligenceDisabled
        unavailable.tapTwice()
        unavailable.settleIdle()
        suite.expect(unavailable.inserter.texts == ["hello world"]
                     && unavailable.corrector.inputs.isEmpty
                     && unavailable.corrector.prewarms.isEmpty
                     && !unavailable.feedback.phases.contains(.correcting),
                     "an unavailable corrector is skipped and never warmed up")

        let missing = DictationSessionHarness(preferences: preferences)
        missing.buildsCorrector = false
        missing.tapTwice()
        missing.settleIdle()
        missing.tapTwice()
        missing.settleIdle()
        suite.expect(missing.inserter.texts == ["hello world", "hello world"] && missing.correctorBuilds == 1,
                     "a corrector that cannot be built is asked for once and skipped")

        let off = DictationSessionHarness()
        off.tapTwice()
        off.settleIdle()
        suite.expect(off.correctorBuilds == 0 && off.inserter.texts == ["hello world"],
                     "correction switched off never builds the corrector")
    }

    private static func failures(_ suite: TestSuite) {
        let empty = DictationSessionHarness()
        empty.configureEngine = { $0.transcript = .success("   ") }
        empty.tapTwice()
        empty.settleIdle()
        suite.expect(empty.phase == .failed(.nothingRecognized) && empty.inserter.texts.isEmpty
                     && empty.feedback.cues.last == .failure,
                     "an empty transcript ends with nothing recognized")
        suite.expect(!empty.escapeArmed, "a failure gives Escape back")
        suite.expect(empty.clock.fire(DictationSession.errorDisplayDuration) && empty.phase == .idle,
                     "the error leaves the HUD after a moment")

        let short = DictationSessionHarness()
        short.audio = DictationAudio(samples: [Float](repeating: 0.2, count: 1_600))
        short.tapTwice()
        short.settleIdle()
        suite.expect(short.phase == .failed(.audioTooShort) && short.engine?.transcribeCount == 0,
                     "too short a recording never reaches the engine")

        let silence = DictationSessionHarness()
        silence.audio = DictationAudio(samples: [Float](repeating: 0, count: 16_000))
        silence.tapTwice()
        silence.settleIdle()
        suite.expect(silence.phase == .failed(.nothingRecognized) && silence.engine?.transcribeCount == 0,
                     "a silent recording is not given to the engine to invent words for")

        let engineError = DictationSessionHarness()
        engineError.configureEngine = { $0.transcript = .failure(DictationError.nothingRecognized) }
        engineError.tapTwice()
        engineError.settleIdle()
        suite.expect(engineError.phase == .failed(.nothingRecognized), "an engine error reaches the HUD")

        let foreign = DictationSessionHarness()
        foreign.configureEngine = { $0.transcript = .failure(CocoaError(.fileReadUnknown)) }
        foreign.tapTwice()
        foreign.settleIdle()
        if case .failed(.underlying) = foreign.phase {
            suite.expect(true, "an unknown error is kept as underlying")
        } else {
            suite.expect(false, "an unknown error is kept as underlying, got \(foreign.phase)")
        }

        let secure = DictationSessionHarness()
        secure.inserter.error = .secureInputActive
        secure.tapTwice()
        secure.settleIdle()
        suite.expect(secure.phase == .failed(.secureInputActive), "a refused insertion explains why")

        let noMic = DictationSessionHarness()
        noMic.recorderStartError = DictationError.noInputDevice
        noMic.press(at: 0)
        noMic.settleIdle()
        suite.expect(noMic.phase == .failed(.noInputDevice) && !noMic.escapeArmed,
                     "a microphone that cannot open ends the dictation while the key is still down")
        noMic.release(at: 1)
        suite.expect(noMic.phase == .failed(.noInputDevice), "the release after a failed start does nothing")
        noMic.recorderStartError = nil
        noMic.press(at: 3)
        suite.expect(noMic.phase == .recording(.pending), "a press after an error starts again")

        // An engine that finds out only by waiting that it cannot run.
        let lateRefusal = DictationSessionHarness()
        lateRefusal.configureEngine = { $0.availabilityValue = .unsupported(.languageNotSupported("xx")) }
        lateRefusal.press(at: 0)
        lateRefusal.settleIdle()
        suite.expect(lateRefusal.phase == .failed(.engineUnavailable)
                     && lateRefusal.recorder?.cancelCount ?? 0 >= 1,
                     "an engine that cannot run is reported while the user still speaks")

        let unprepared = DictationSessionHarness()
        unprepared.configureEngine = { $0.prepareError = DictationError.modelMissing }
        unprepared.press(at: 0)
        unprepared.settleIdle()
        suite.expect(unprepared.phase == .failed(.modelMissing) && unprepared.inserter.texts.isEmpty,
                     "an engine that fails to load ends the dictation")

        suite.expect(DictationSession.error(for: .needsInstall(estimatedBytes: nil)) == .speechModelNotInstalled
                     && DictationSession.error(for: .installing(progress: 0.5)) == .engineUnavailable
                     && DictationSession.error(for: .unsupported(.modelMissing)) == .modelMissing
                     && DictationSession.error(for: .unsupported(.languageNotSupported("xx"))) == .engineUnavailable
                     && DictationSession.error(for: .available) == nil,
                     "engine availability maps to the error the HUD shows")
        suite.expect(DictationSession.dictationError(from: CancellationError()) == .cancelled
                     && DictationSession.dictationError(from: DictationError.audioTooShort) == .audioTooShort,
                     "thrown errors map to typed dictation errors")
    }

    private static func refusedStarts(_ suite: TestSuite) {
        let secure = DictationSessionHarness()
        secure.permissions.secureInput = true
        secure.press(at: 0)
        suite.expect(secure.phase == .failed(.secureInputActive) && secure.recorders.isEmpty,
                     "secure input refuses a dictation before the microphone opens")

        let untrusted = DictationSessionHarness()
        untrusted.permissions.accessibility = false
        untrusted.press(at: 0)
        suite.expect(untrusted.phase == .failed(.accessibilityPermissionDenied)
                     && untrusted.permissions.accessibilityRequests == 1 && untrusted.recorders.isEmpty,
                     "without Accessibility the user is asked first instead of speaking in vain")

        let denied = DictationSessionHarness()
        denied.permissions.microphone = .denied
        denied.press(at: 0)
        suite.expect(denied.phase == .failed(.microphonePermissionDenied) && denied.recorders.isEmpty,
                     "a denied microphone is explained")

        let undecided = DictationSessionHarness()
        undecided.permissions.microphone = .undetermined
        undecided.press(at: 0)
        suite.expect(undecided.phase == .idle && undecided.permissions.microphoneRequests == 1
                     && undecided.recorders.isEmpty && !undecided.escapeArmed,
                     "an undecided microphone shows the system prompt and records nothing")
        undecided.release(at: 0.1)
        undecided.permissions.microphone = .granted
        undecided.press(at: 2)
        suite.expect(undecided.phase == .recording(.pending), "the next press after granting records")

        let noEngine = DictationSessionHarness()
        noEngine.buildsEngine = false
        noEngine.press(at: 0)
        suite.expect(noEngine.phase == .failed(.engineUnavailable) && noEngine.recorders.isEmpty,
                     "no engine is reported as unavailable")

        let noRecorder = DictationSessionHarness()
        noRecorder.buildsRecorder = false
        noRecorder.press(at: 0)
        suite.expect(noRecorder.phase == .failed(.noInputDevice), "no recorder reads as no microphone")

        // What the engine knows at once refuses the dictation before the
        // microphone opens, the start sound plays or the HUD listens.
        let known: [(DictationEngineAvailability, DictationError, String)] = [
            (.unsupported(.noModelSelected), .noModelSelected, "Whisper without a selected model"),
            (.unsupported(.modelMissing), .modelMissing, "Whisper whose model file is gone"),
            (.needsInstall(estimatedBytes: nil), .speechModelNotInstalled,
             "Apple's engine without its speech model"),
        ]
        for (availability, error, name) in known {
            let refused = DictationSessionHarness()
            refused.configureEngine = { $0.knownAvailabilityValue = availability }
            refused.press(at: 0)
            suite.expect(refused.phase == .failed(error) && refused.recorders.isEmpty
                         && refused.feedback.cues == [.failure]
                         && !refused.feedback.phases.contains(.recording(.pending))
                         && !refused.escapeArmed,
                         "\(name) is refused before the microphone opens")
            refused.settle(until: { refused.engine?.availabilityCount == 1 })
            suite.expect(refused.engine?.availabilityCount == 1,
                         "a refusal asks the engine again, so a model installed meanwhile counts next time")
        }
        suite.expect(DictationSession.startRefusal(for: nil) == nil
                     && DictationSession.startRefusal(for: .available) == nil
                     && DictationSession.startRefusal(for: .installing(progress: 0.2)) == nil
                     && DictationSession.startRefusal(for: .unsupported(.languageNotSupported("xx")))
                        == .engineUnavailable,
                     "only a state the user has to change refuses a dictation before it starts")

        let installing = DictationSessionHarness()
        installing.configureEngine = { $0.knownAvailabilityValue = .installing(progress: 0.5) }
        installing.press(at: 0)
        suite.expect(installing.phase == .recording(.pending),
                     "an install under way may finish while the user speaks, so recording starts")
    }

    private static func cancellation(_ suite: TestSuite) {
        let escaped = DictationSessionHarness()
        escaped.press(at: 0)
        escaped.settle(until: { escaped.recorder?.startCount == 1 })
        escaped.session.handle(.escape)
        suite.expect(escaped.phase == .idle && escaped.recorder?.cancelCount ?? 0 >= 1
                     && !escaped.escapeArmed && !escaped.clock.isPending(60),
                     "Escape throws a recording away and closes the microphone")
        escaped.release(at: 0.2)
        escaped.settle()
        suite.expect(escaped.phase == .idle && escaped.inserter.texts.isEmpty
                     && escaped.engine?.transcribeCount == 0,
                     "nothing is transcribed after an Escape")

        let midway = DictationSessionHarness()
        midway.configureEngine = { $0.holdsTranscription = true }
        midway.tapTwice()
        midway.settle(until: { midway.engine?.isWaiting == true }, timeout: 2)
        suite.expect(midway.phase == .transcribing, "the transcription is under way")
        midway.press(at: 3)
        midway.release(at: 3.1)
        suite.expect(midway.phase == .transcribing && midway.recorders.count == 1,
                     "a press while transcribing starts nothing")
        midway.session.handle(.escape)
        suite.expect(midway.phase == .idle, "Escape also stops a transcription")
        midway.engine?.release()
        midway.settle()
        suite.expect(midway.inserter.texts.isEmpty && midway.phase == .idle,
                     "a transcription that finishes after a cancel is dropped")

        let suspended = DictationSessionHarness()
        suspended.press(at: 0)
        suspended.session.shortcutWasSuspended()
        suite.expect(suspended.phase == .idle && suspended.recorder?.cancelCount ?? 0 >= 1,
                     "giving the shortcut back cancels a recording that waits for its release")
        suspended.press(at: 1)
        suite.expect(suspended.phase == .recording(.pending),
                     "after the shortcut returns, a press is a fresh start")

        let shutDown = DictationSessionHarness()
        shutDown.tapTwice()
        shutDown.settleIdle()
        shutDown.press(at: 5)
        shutDown.session.shutDown()
        suite.expect(shutDown.phase == .idle && !shutDown.escapeArmed && shutDown.engine?.unloadCount == 1
                     && !shutDown.session.hasEngine && !shutDown.clock.isPending(60),
                     "shutting down stops the recording and frees the model")
    }

    private static func limits(_ suite: TestSuite) {
        let limited = DictationSessionHarness()
        limited.press(at: 0)
        limited.clock.now = 1
        limited.clock.fire(DictationActivationMode.holdThreshold)
        limited.settle(until: { limited.recorder?.startCount == 1 })
        limited.clock.now = 60
        suite.expect(limited.clock.fire(60) && limited.phase == .transcribing,
                     "the time limit ends a hold that is never let go")
        limited.release(at: 70)
        limited.settleIdle()
        suite.expect(limited.inserter.texts == ["hello world"], "what was said before the limit is inserted")

        let ended = DictationSessionHarness()
        ended.tapTwice()
        ended.settleIdle()
        ended.press(at: 5)
        ended.release(at: 5.1)
        ended.settle(until: { ended.recorders.count == 2 && ended.recorder?.startCount == 1 })
        ended.recorder?.endOnItsOwn()
        ended.settle(until: { ended.phase != .recording(.toggle) }, timeout: 2)
        ended.settleIdle()
        suite.expect(ended.inserter.texts.count == 2 && ended.phase == .idle,
                     "a recorder that stops on its own is transcribed")
    }

    private static func engines(_ suite: TestSuite) {
        let harness = DictationSessionHarness()
        harness.tapTwice()
        harness.settleIdle()
        var whisper = DictationSessionHarness.preferences
        whisper.engine = .whisper
        whisper.whisperModelID = "base"
        harness.session.apply(whisper)
        suite.expect(harness.engines.first?.unloadCount == 1 && !harness.session.hasEngine,
                     "switching engine frees the old model")
        harness.tapTwice()
        harness.settleIdle()
        suite.expect(harness.engine?.kind == .whisper && harness.engine?.modelID == "base",
                     "the next dictation builds the chosen engine and model")
        whisper.whisperModelID = "small"
        harness.session.apply(whisper)
        suite.expect(harness.engines.last?.unloadCount == 1, "switching Whisper model frees the old one")

        let busy = DictationSessionHarness()
        busy.press(at: 0)
        var tapOnly = DictationSessionHarness.preferences
        tapOnly.activationMode = .tapOnly
        busy.session.apply(tapOnly)
        suite.expect(busy.phase == .recording(.pending), "changing only the mode keeps the recording")
        var other = DictationSessionHarness.preferences
        other.engine = .whisper
        busy.session.apply(other)
        suite.expect(busy.phase == .idle && busy.recorder?.cancelCount ?? 0 >= 1,
                     "switching engine mid-recording cancels the recording that used it")

        typealias Residency = DictationWhisperModelResidency
        suite.expect(Residency.change(from: nil, to: "base", isLaunch: true) == .keep
                     && Residency.change(from: nil, to: "base", isLaunch: false) == .load
                     && Residency.change(from: "base", to: "small", isLaunch: false) == .load
                     && Residency.change(from: "base", to: "base", isLaunch: false) == .keep
                     && Residency.change(from: nil, to: nil, isLaunch: false) == .keep,
                     "a newly chosen Whisper model is loaded ahead of use, except at launch")
        suite.expect(Residency.change(from: "base", to: nil, isLaunch: false) == .release,
                     "deselecting or deleting the model, or choosing Apple's engine, frees the loaded model")
    }

    /// A model read again after an idle unload, or a permission prompt,
    /// keeps the engine busy after the user stops: the microphone must
    /// close at once all the same.
    private static func slowEngine(_ suite: TestSuite) {
        let slow = DictationSessionHarness()
        slow.configureEngine = { $0.holdsPreparation = true }
        slow.press(at: 0)
        slow.release(at: 0.1)
        slow.settle(until: { slow.recorder?.startCount == 1 && slow.engine?.isPreparing == true }, timeout: 2)
        suite.expect(slow.engine?.isPreparing == true && slow.phase == .recording(.toggle),
                     "the engine loads while the user speaks")
        slow.press(at: 2)
        slow.release(at: 2.1)
        slow.settle(until: { slow.recorder?.stopCount == 1 }, timeout: 2)
        suite.expect(slow.recorder?.stopCount == 1 && slow.engine?.transcribeCount == 0
                     && slow.phase == .transcribing,
                     "the microphone closes when the user stops, before the engine is ready")
        slow.engine?.finishPreparing()
        slow.settleIdle()
        suite.expect(slow.inserter.texts == ["hello world"] && slow.engine?.transcribeCount == 1,
                     "the recording is transcribed once the engine is ready")

        let cancelled = DictationSessionHarness()
        cancelled.configureEngine = { $0.holdsPreparation = true }
        cancelled.tapTwice()
        cancelled.settle(until: { cancelled.recorder?.stopCount == 1 }, timeout: 2)
        cancelled.session.handle(.escape)
        cancelled.engine?.finishPreparing()
        cancelled.settle()
        suite.expect(cancelled.phase == .idle && cancelled.inserter.texts.isEmpty
                     && cancelled.engine?.transcribeCount == 0,
                     "Escape while the engine loads drops the recording")

        let failing = DictationSessionHarness()
        failing.configureEngine = {
            $0.holdsPreparation = true
            $0.prepareError = DictationError.modelMissing
        }
        failing.tapTwice()
        failing.settle(until: { failing.recorder?.stopCount == 1 }, timeout: 2)
        failing.engine?.finishPreparing()
        failing.settleIdle()
        suite.expect(failing.phase == .failed(.modelMissing) && failing.recorder?.stopCount == 1
                     && failing.engine?.transcribeCount == 0,
                     "an engine that fails to load after the user stopped reports its error")
    }
}

// MARK: - HUD

enum DictationHUDSupportTests {
    static func run(_ suite: TestSuite) {
        let strings = DictationControlStrings.enUS
        suite.expect(DictationHUDContent.make(for: .idle, strings: strings) == nil
                     && DictationHUDContent.make(for: .failed(.cancelled), strings: strings) == nil,
                     "the HUD hides when idle or cancelled")

        let pending = DictationHUDContent.make(for: .recording(.pending), strings: strings)
        let hold = DictationHUDContent.make(for: .recording(.hold), strings: strings)
        let toggle = DictationHUDContent.make(for: .recording(.toggle), strings: strings)
        suite.expect(pending?.indicator == .level && pending?.tone == .recording
                     && pending?.title == strings.hudListening
                     && pending?.detail == strings.hudEscapeToCancel,
                     "an undecided recording shows the meter and how to cancel")
        suite.expect(hold?.detail?.contains(strings.hudReleaseToFinish) == true
                     && toggle?.detail?.contains(strings.hudPressAgainToFinish) == true
                     && toggle?.detail?.contains(strings.hudEscapeToCancel) == true,
                     "a resolved recording says how it ends")

        for phase in [DictationPhase.transcribing, .correcting] {
            let content = DictationHUDContent.make(for: phase, strings: strings)
            suite.expect(content?.indicator == .progress && content?.tone == .working
                         && content?.detail == strings.hudEscapeToCancel,
                         "\(phase) shows progress and can still be cancelled")
        }
        let inserting = DictationHUDContent.make(for: .inserting, strings: strings)
        suite.expect(inserting?.indicator == .progress && inserting?.detail == nil
                     && inserting?.title == strings.hudInserting,
                     "inserting cannot be cancelled any more")

        let failed = DictationHUDContent.make(for: .failed(.secureInputActive), strings: strings)
        suite.expect(failed?.tone == .failure && failed?.indicator == DictationHUDContent.Indicator.none
                     && failed?.title == strings.errorSecureInput,
                     "a failure shows its reason")

        let errors: [DictationError] = [
            .microphonePermissionDenied, .speechPermissionDenied, .accessibilityPermissionDenied,
            .noInputDevice, .noModelSelected, .modelMissing, .speechModelNotInstalled, .engineUnavailable,
            .audioTooShort,
            .nothingRecognized, .secureInputActive, .insertionFailed,
        ]
        for language in AppLanguage.allCases {
            let localized = FeatureStrings.dictationControl(language)
            let messages = errors.map(localized.message(for:))
            suite.expect(Set(messages).count == errors.count && !messages.contains(""),
                         "every dictation error has its own message in \(language)")
            suite.expect(localized.message(for: .underlying("dlopen failed: secret path"))
                            == localized.errorGeneric,
                         "diagnostic details are never shown in \(language)")
        }

        var history = DictationLevelHistory(count: 3)
        history.append(0.5)
        history.append(2)
        history.append(.nan)
        suite.expect(history.bars == [0.5, 1, 0], "levels are kept newest last and clamped")
        history.append(-1)
        suite.expect(history.bars == [1, 0, 0], "the oldest bar scrolls away")
        history.reset()
        suite.expect(history.bars == [0, 0, 0] && DictationLevelHistory(count: 0).bars.count == 1,
                     "a reset meter is empty and never has no bars")
    }
}

// MARK: - Strings

enum DictationControlStringsTests {
    static func run(_ suite: TestSuite) {
        let english = Mirror(reflecting: DictationControlStrings.enUS).children.compactMap { $0.value as? String }
        for language in AppLanguage.allCases {
            let strings = FeatureStrings.dictationControl(language)
            let values = Mirror(reflecting: strings).children.compactMap { $0.value as? String }
            suite.expect(values.count == english.count && values.allSatisfy { !$0.isEmpty },
                         "dictation control strings are filled in for \(language)")
            if language != .enUS {
                suite.expect(strings.hudListening != DictationControlStrings.enUS.hudListening
                             && strings.errorSecureInput != DictationControlStrings.enUS.errorSecureInput,
                             "dictation control strings are translated for \(language)")
            }
        }
    }
}
