// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AVFoundation
import AppKit
import CoreMedia

/// The two audio choices shared by both recorder modes. They write through to
/// preferences immediately, so the selection and Settings always start alike.
final class RecorderSelectionAudioOptions: ObservableObject {
    private let defaults: UserDefaults

    @Published var systemAudio: Bool {
        didSet { defaults.set(systemAudio, forKey: DefaultsKey.recorderSystemAudio) }
    }
    @Published var microphone: Bool {
        didSet { defaults.set(microphone, forKey: DefaultsKey.recorderMicrophone) }
    }

    var hasSource: Bool { RecorderSupport.hasAudioSource(systemAudio: systemAudio, microphone: microphone) }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        systemAudio = defaults.bool(forKey: DefaultsKey.recorderSystemAudio)
        microphone = defaults.bool(forKey: DefaultsKey.recorderMicrophone)
    }
}

/// One recording, from the first frame to the closed file. Everything that
/// only exists while recording lives here and dies with it, so the service
/// itself keeps nothing running between recordings.
// Capture callbacks cross queues. Writer access is serialized by writerQueue;
// startup/stop ownership and audio selection use their gates/locks. Sources are
// stopped and drained before finalization; UI samplers run on the main actor.
private final class RecorderSession: NSObject, RecorderCaptureEngineDelegate, @unchecked Sendable {
    let take: RecorderTakeStore.Take
    let region: RecorderSupport.Region?
    var isAudioOnly: Bool { region == nil }
    private let engine = RecorderCaptureEngine()
    private let pauseClock: RecorderPauseClock
    private let microphone: RecorderMicrophoneCapture?
    private let capturesSystemAudio: Bool
    /// The Mac's sound read once per process, when the audio system grants
    /// one. Both it and the stream's audio run whenever the Mac's sound is
    /// wanted; which of the two the file receives is settled in `start()`.
    private var systemAudioTap: RecorderSystemAudioTap?
    private var audioDeviceWatch: RecorderAudioDeviceWatch?
    private let audioSelectionLock = NSLock()
    private var prefersTapAudio = false
    private var writesTapAudio: Bool {
        get { audioSelectionLock.withLock { prefersTapAudio } }
        set { audioSelectionLock.withLock { prefersTapAudio = newValue } }
    }
    /// Raised when a device or process change costs the tap its reader mid
    /// recording. One way, and read from the audio threads, so it is the flag
    /// type rather than a plain Bool.
    private let tapReaderLost = RecorderAudioFlag()
    /// Whether the stream heard sound at all, and whether it heard sound the
    /// tap was there to hear. They differ only for an app's tap, which can be
    /// built after the stream first hears the app.
    private let streamHeard = RecorderAudioFlag()
    private let streamHeardSinceTap = RecorderAudioFlag()
    private let pointer: RecorderPointerSampler?
    private let typing: RecorderTypingSampler?
    private let writerQueue = DispatchQueue(label: "com.vorssaint.recorder.writer",
                                            qos: .userInitiated)
    private let startGate = RecorderStartGate()
    /// Immutable for the whole session, which is what makes it safe to touch
    /// from the capture queue while the main thread watches the clock.
    private let writer: RecorderWriter

    private(set) var finalizationFailure: RecorderFailure?

    var onUnexpectedStop: ((RecorderFailure) -> Void)?
    var onMicrophoneUnavailable: (() -> Void)?

    init(take: RecorderTakeStore.Take,
          region: RecorderSupport.Region?,
          writer: RecorderWriter,
          pauseClock: RecorderPauseClock,
          capturesSystemAudio: Bool,
          capturesMicrophone: Bool) {
        self.take = take
        self.region = region
        self.writer = writer
        self.pauseClock = pauseClock
        self.capturesSystemAudio = capturesSystemAudio
        microphone = capturesMicrophone ? RecorderMicrophoneCapture() : nil
        pointer = region.map { RecorderPointerSampler(region: $0, pauseClock: pauseClock) }
        typing = region == nil ? nil : RecorderTypingSampler(pauseClock: pauseClock)
        super.init()
        engine.delegate = self
        microphone?.onSample = { [weak self] sampleBuffer in
            self?.append(sampleBuffer, kind: .microphone)
        }
        if isAudioOnly {
            microphone?.onUnavailable = { [weak self] in
                guard let self, self.startGate.isAuthorized else { return }
                self.onUnexpectedStop?(.microphoneUnavailable)
            }
        }
    }

    func start(frameRate: Int,
               capturesSystemAudio: Bool,
               excludedWindowNumbers: [Int]) async -> RecorderFailure? {
        guard startGate.begin() else { return .streamFailed }
        var started = false
        defer {
            if !started {
                audioDeviceWatch?.stop()
                audioDeviceWatch = nil
            }
            startGate.finish()
        }
        if isAudioOnly {
            audioDeviceWatch = RecorderAudioDeviceWatch.start(microphone: microphone != nil,
                                                              systemAudio: capturesSystemAudio) { [weak self] in
                guard let self, self.startGate.isAuthorized else { return }
                self.onUnexpectedStop?(.audioDeviceChanged)
            }
            guard audioDeviceWatch != nil else {
                _ = startGate.claimStartFailure()
                return .streamFailed
            }
        }
        guard writer.start() else {
            _ = startGate.claimStartFailure()
            return .writerFailed
        }
        if capturesSystemAudio {
            systemAudioTap = await RecorderSystemAudioTap.make(hearing: region.flatMap(Self.windowOwner))
        }
        let tap = systemAudioTap
        // A tap that has not yet heard sound on this Mac may be waiting on a
        // permission, and it answers that with silence, not an error. The
        // stream's sound is written until the tap has proven itself.
        writesTapAudio = tap != nil
            && UserDefaults.standard.bool(forKey: DefaultsKey.recorderSystemAudioTapVerified)
        tap?.onSample = { [weak self] sampleBuffer in
            self?.appendTapSample(sampleBuffer)
        }
        tap?.onReaderLost = { [weak self] in self?.tapReaderLost.raise() }
        if isAudioOnly {
            tap?.onDeviceChange = { [weak self] in
                DispatchQueue.main.async { [weak self] in
                    guard let self, self.startGate.isAuthorized else { return }
                    self.onUnexpectedStop?(.audioDeviceChanged)
                }
            }
        }
        if region != nil || capturesSystemAudio {
            if let failure = await engine.start(region: region,
                                                frameRate: frameRate,
                                                capturesSystemAudio: capturesSystemAudio,
                                                excludedWindowNumbers: excludedWindowNumbers,
                                                willStartCapture: { [writerQueue, writer] time in
                                                    writerQueue.sync { writer.beginSession(at: time) }
                                                },
                                                isCancelled: { [weak self] in
                                                    self?.startGate.isAuthorized != true
                                                }) {
                await tap?.stop()
                cancelFailedStartIfEmpty()
                return failure
            }
        } else {
            writerQueue.sync { writer.beginSession(at: CMClockGetTime(CMClockGetHostTimeClock())) }
        }
        guard startGate.isAuthorized else {
            await tap?.stop()
            await engine.stop()
            return .streamFailed
        }
        // The tap starts before the microphone so the Mac's sound has the
        // shortest possible gap at the head of the file while it comes up.
        let clock = CMClockGetHostTimeClock()
        if let tap {
            let started = await tap.start(synchronizingTo: clock)
            // A trusted tap that could not build a reader this time (no output
            // device, or a permission just revoked) would otherwise leave the
            // file's sound silent, since the stream's copy is being dropped.
            if writesTapAudio, !started { writesTapAudio = false }
        }
        guard startGate.isAuthorized else {
            await tap?.stop()
            await engine.stop()
            return .streamFailed
        }
        if let microphone {
            if await microphone.start(synchronizingTo: clock) == false {
                if isAudioOnly {
                    await tap?.stop()
                    await microphone.stop()
                    await engine.stop()
                    cancelFailedStartIfEmpty()
                    return .microphoneUnavailable
                }
                onMicrophoneUnavailable?()
            }
            guard startGate.isAuthorized else {
                await tap?.stop()
                await microphone.stop()
                await engine.stop()
                return .streamFailed
            }
        }
        // This method is nonisolated and async, so its body runs on the
        // cooperative pool however main-actor the caller was (SE-0338). The
        // two samplers install AppKit event monitors, which belong to the
        // main thread's dispatch, so they are started and stopped there.
        if !isAudioOnly {
            await MainActor.run {
                pointer?.start()
                typing?.start()
            }
        }
        started = true
        return nil
    }

    var hasCapturedAudio: Bool {
        isAudioOnly && writerQueue.sync { writer.hasAnyMedia }
    }

    private func cancelFailedStartIfEmpty() {
        // The system stream may deliver audio before microphone startup fails.
        // Leave that writer available to Stop after its sources have drained.
        if !hasCapturedAudio, startGate.claimStartFailure() {
            writerQueue.sync { writer.cancel() }
        }
    }

    /// The app whose window is being recorded, so the sound follows the
    /// picture. Nothing for a display, and nothing for a window of our own:
    /// this process plays the volume mixer's re-render of every other app.
    private static func windowOwner(of region: RecorderSupport.Region) -> pid_t? {
        RecorderSupport.systemAudioApp(
            windowOwner: region.windowID.flatMap(WindowServerSupport.ownerProcessID(ofWindowID:)),
            ownProcess: ProcessInfo.processInfo.processIdentifier)
    }

    var isPaused: Bool { pauseClock.isPaused }

    func pause(at time: CFTimeInterval) -> Bool {
        pauseClock.pause(at: time)
    }

    func resume(at time: CFTimeInterval) -> Bool {
        pauseClock.resume(at: time)
    }

    func elapsed(at time: CFTimeInterval) -> Double {
        pauseClock.elapsed(at: time)
    }

    /// Stops the stream first and waits for it, so the file is closed knowing
    /// no further frame can arrive.
    func stop() async -> Bool {
        let end = CMClockGetTime(CMClockGetHostTimeClock())
        let ownsFinalization = startGate.cancelAndClaimStop()
        await startGate.waitUntilFinished()
        guard ownsFinalization else { return false }
        audioDeviceWatch?.stop()
        audioDeviceWatch = nil
        let tap = systemAudioTap
        async let tapStop: Void = { if let tap { await tap.stop() } }()
        if let microphone {
            async let microphoneStop: Void = microphone.stop()
            await engine.stop()
            await microphoneStop
        } else {
            await engine.stop()
        }
        await tapStop
        // A tap that lost its reader was cut short by a device or process
        // change, not by a missing permission, so this recording proves
        // nothing either way.
        if let tap, !tapReaderLost.value {
            UserDefaults.standard.set(
                RecorderSupport.trustsSystemAudioTap(previously: writesTapAudio,
                                                     tapHeardSound: tap.heardSound,
                                                     streamHeardSound: streamHeardSound(against: tap)),
                forKey: DefaultsKey.recorderSystemAudioTapVerified)
        }
        let (track, typingTrack): (RecorderPointerTrack?, RecorderTypingTrack?) = isAudioOnly
            ? (nil, nil) : await MainActor.run { (pointer?.stop(), typing?.stop()) }
        writerQueue.sync {}
        let hasMedia = writer.hasRequiredMedia
        let written = await writer.finish(at: end)
        if written, isAudioOnly, !hasMedia {
            finalizationFailure = .noMedia
        } else if !written {
            finalizationFailure = isAudioOnly && !hasMedia && !writer.didFail ? .noMedia : .writerFailed
        }
        if written, let track, !track.isEmpty {
            try? track.encoded().write(to: take.pointerURL, options: .atomic)
        }
        if written, let typingTrack, !typingTrack.isEmpty, let data = typingTrack.encoded() {
            try? data.write(to: take.typingURL, options: .atomic)
        }
        return written
    }

    /// Whether the stream heard sound the tap should have heard too. An app's
    /// tap that never ran through a recording in which the stream heard the
    /// app cannot hear that app at all, so all of the stream's sound counts
    /// against it, as against the whole Mac's tap.
    private func streamHeardSound(against tap: RecorderSystemAudioTap) -> Bool {
        tap.ranPipeline ? streamHeardSinceTap.value : streamHeard.value
    }

    func captureEngine(_ engine: RecorderCaptureEngine,
                       didOutput sampleBuffer: CMSampleBuffer,
                       of kind: RecorderCaptureEngine.Kind) {
        if kind == .systemAudio {
            // The stream keeps listening even when the tap is written: a tap
            // that stays silent through sound the stream heard has lost its
            // permission, and the next recording goes back to the stream.
            if !streamHeardSinceTap.value, RecorderAudioProbe.containsSound(sampleBuffer) {
                streamHeard.raise()
                let tap = systemAudioTap
                let time = CMSampleBufferGetPresentationTimeStamp(sampleBuffer)
                if RecorderSupport.streamSoundCountsAgainstTap(at: time,
                                                               hearsOneApp: tap?.hearsOneApp == true,
                                                               pipelineStart: tap?.pipelineStart ?? 0) {
                    streamHeardSinceTap.raise()
                }
            }
            if writesTapAudio, !tapReaderLost.value { return }
        }
        append(sampleBuffer, kind: kind)
    }

    private func appendTapSample(_ sampleBuffer: CMSampleBuffer) {
        guard writesTapAudio, !tapReaderLost.value else { return }
        append(sampleBuffer, kind: .systemAudio)
    }

    func captureEngine(_ engine: RecorderCaptureEngine, didStopWith failure: RecorderFailure) {
        onUnexpectedStop?(failure)
    }

    private func append(_ sampleBuffer: CMSampleBuffer, kind: RecorderCaptureEngine.Kind) {
        writerQueue.async { [writer] in
            writer.append(sampleBuffer, kind: kind)
        }
    }
}

/// The screen recorder: picks an area the same way the screenshot tool does,
/// records it with either optional sound source, and leaves a video file behind.
///
/// At rest it holds no recorder resource; the shared capture service owns the
/// optional global shortcut. The stream, writer, floating indicator and the
/// one timer that draws elapsed time are created only while recording.
final class ScreenRecorderService: ObservableObject {
    static let shared = ScreenRecorderService()

    @Published private(set) var isRecording = false
    @Published private(set) var isPaused = false
    @Published private(set) var elapsedSeconds = 0
    private var session: RecorderSession?
    private var indicator: RecorderIndicator?
    @Published private(set) var recoverableAudio: [RecorderTakeStore.Take] = []
    private var recoveryRefresh = 0
    private var editors: [RecorderEditorController] = []
    private var mediaOwnedEditorIDs: Set<ObjectIdentifier> = []
    private var elapsedTimer: Timer?
    private var countdown: DispatchWorkItem?
    private var countdownRemaining = 0
    private var pendingStartGeneration = 0
    private var isPendingAudioStart = false
    private var isTerminating = false
    private let pendingAudioWork = DispatchGroup()
    @Published private var isAwaitingMicrophone = false
    @Published private var isPreparingRecording = false
    private var sleepActivity: NSObjectProtocol?
    /// Set while a stop is being finalized, so a second press of the shortcut
    /// cannot start a recording on top of one still closing its file.
    @Published private var isFinishing = false
    private var videoQuitDeadline: SuspendingClock.Instant?
    /// Set while the disk is being asked how much room is left, so a slow
    /// answer cannot pile the next second's question on top of it.
    private var isCheckingDisk = false

    private var strings: RecorderFeatureStrings {
        FeatureStrings.recorder(L10n.shared.language)
    }

    private init() {}

    // MARK: - Preferences

    func syncWithPreferences() {
        guard AppFeature.screenRecorder.isAvailable else {
            teardownSurfaces()
            return
        }
        sweepTakes()
    }

    /// Uninstalling the feature in the hub has to take everything off the
    /// screen, but a recording in progress still finishes into a file: losing
    /// what was already recorded would be worse than the delay.
    private func teardownSurfaces() {
        invalidatePendingStart()
        let recorderOwnedEditors = editors.filter {
            !mediaOwnedEditorIDs.contains(ObjectIdentifier($0))
        }
        for editor in recorderOwnedEditors {
            editor.close()
        }
        if session != nil {
            stop()
        }
    }

    // MARK: - Editor

    @discardableResult
    func openEditor(with take: RecorderTakeStore.Take,
                    owner: AppFeature = .screenRecorder) -> Bool {
        guard owner.isAvailable else { return false }
        WindowActivationPolicy.retain()
        let editor = RecorderEditorController(take: take)
        editors.append(editor)
        if owner == .mediaTools { mediaOwnedEditorIDs.insert(ObjectIdentifier(editor)) }
        editor.show()
        return true
    }

    func editorDidClose(_ editor: RecorderEditorController) {
        guard editors.contains(where: { $0 === editor }) else { return }
        editors.removeAll { $0 === editor }
        mediaOwnedEditorIDs.remove(ObjectIdentifier(editor))
        WindowActivationPolicy.release()
    }

    func closeEditors(ownedBy owner: AppFeature) {
        guard owner == .mediaTools else { return }
        let targets = editors.filter { mediaOwnedEditorIDs.contains(ObjectIdentifier($0)) }
        for editor in targets { editor.close() }
    }

    // MARK: - Entry

    /// The one control the shortcut, the panel tile and the command bar all
    /// use: it starts when nothing is running and stops when something is.
    func toggle() {
        if stopOrCancelActiveCapture() { return }
        ScreenCaptureService.shared.capture(initial: .recording)
    }

    var isRecordingAudio: Bool {
        isRecording && session?.isAudioOnly == true && !isFinishing
    }

    var activeAudioTakeID: UUID? {
        isRecordingAudio ? session?.take.id : nil
    }

    func stopAudioRecording(takeID: UUID) {
        guard activeAudioTakeID == takeID, !isTerminating else { return }
        stop()
    }

    var activeVideoTakeID: UUID? {
        guard !isFinishing, session?.isAudioOnly == false else { return nil }
        return session?.take.id
    }

    var pendingVideoStart: Int? {
        countdownIsPending || (isPreparingRecording && !isPendingAudioStart) ? pendingStartGeneration : nil
    }

    func runVideoCommand(takeID: UUID?, pendingStart: Int?) {
        guard !isTerminating else { return }
        if let takeID {
            guard activeVideoTakeID == takeID else { return }
            stop()
        } else if let pendingStart {
            guard pendingVideoStart == pendingStart else { return }
            _ = stopOrCancelActiveCapture()
        } else {
            guard !hasActiveCapture else { return }
            toggle()
        }
    }

    func toggleAudioRecording(allowsStarting: Bool = true, allowsStopping: Bool = true) {
        guard AppFeature.screenRecorder.isAvailable, !isTerminating else { return }
        if allowsStarting, !hasActiveCapture, !checkAudioCaptureAvailability() { return }
        let audio = RecorderSelectionAudioOptions()
        switch RecorderSupport.audioShortcutAction(isActive: hasActiveCapture,
                                                    isRecordingAudio: isRecordingAudio,
                                                    hasSource: audio.hasSource) {
        case .start:
            guard allowsStarting else { return }
            recordAudio(systemAudio: audio.systemAudio, microphone: audio.microphone)
        case .stop:
            if allowsStopping { stop() }
        case .ignore:
            break
        case .needsSource:
            guard allowsStarting else { return }
            QuickToolHUD.show(icon: "waveform", message: strings.audioSourcesRequired)
        }
    }

    private func checkAudioCaptureAvailability() -> Bool {
        guard ScreenCaptureService.shared.canStartAudioCapture else {
            // Keep the current chooser or countdown visible.
            NSSound.beep()
            return false
        }
        return true
    }

    func recordAudio(systemAudio: Bool, microphone: Bool) {
        guard !isTerminating, AppFeature.screenRecorder.isAvailable, !hasActiveCapture,
              RecorderSupport.hasAudioSource(systemAudio: systemAudio, microphone: microphone) else { return }
        guard checkAudioCaptureAvailability() else { return }
        guard RecorderSupport.canStart(freeBytes: RecorderTakeStore.shared.freeBytes()) else {
            reportNoSpace()
            return
        }
        pendingStartGeneration &+= 1
        let generation = pendingStartGeneration
        if microphone, Permissions.shared.microphone != .granted {
            guard Permissions.shared.microphone == .undetermined else {
                report(.microphoneUnavailable)
                return
            }
            isAwaitingMicrophone = true
            isPendingAudioStart = true
            Permissions.shared.requestMicrophone { [weak self] granted in
                guard let self, self.pendingStartIsAuthorized(generation) else { return }
                self.isPendingAudioStart = false
                self.isAwaitingMicrophone = false
                if granted { self.recordAudio(systemAudio: systemAudio, microphone: microphone) }
                else { self.report(.microphoneUnavailable) }
            }
            return
        }
        let container = RecorderTakeStore.AudioContainer(systemAudio: systemAudio, microphone: microphone)
        guard let take = RecorderTakeStore.shared.makeTake(audioContainer: container) else {
            report(.writerFailed)
            return
        }
        let clock = RecorderPauseClock()
        let url = take.videoURL
        isPreparingRecording = true
        isPendingAudioStart = true
        pendingAudioWork.enter()
        RecorderWriter.prepare(url: url, pixelSize: .zero, audioOnly: true, frameRate: 1,
            capturesSystemAudio: systemAudio, capturesMicrophone: microphone, pauseClock: clock) { [weak self, pendingAudioWork] writer in
            defer { pendingAudioWork.leave() }
            guard let self, self.pendingStartIsAuthorized(generation), self.session == nil,
                  !self.isFinishing else {
                writer?.cancel()
                RecorderTakeStore.shared.delete(take)
                return
            }
            self.isPreparingRecording = false
            self.isPendingAudioStart = false
            guard let writer else {
                RecorderTakeStore.shared.delete(take)
                self.report(.writerFailed)
                return
            }
            let session = RecorderSession(take: take, region: nil, writer: writer,
                pauseClock: clock, capturesSystemAudio: systemAudio, capturesMicrophone: microphone)
            self.startPreparedRecording(session, frameRate: 1, capturesSystemAudio: systemAudio,
                                        generation: generation)
        }
    }

    var hasActiveCapture: Bool {
        isRecording || session != nil || countdown != nil || isAwaitingMicrophone
            || isPreparingRecording || isFinishing
    }

    /// A pending video start, including the prompt before the first tick.
    var countdownIsPending: Bool {
        countdown != nil || (isAwaitingMicrophone && !isPendingAudioStart)
    }

    func stopOrCancelActiveCapture() -> Bool {
        if isRecording || session != nil {
            stop()
            return true
        }
        if countdown != nil {
            invalidatePendingStart()
            return true
        }
        if isAwaitingMicrophone || isPreparingRecording {
            invalidatePendingStart()
            return true
        }
        return isFinishing
    }

    func prepareForSelection() -> Bool {
        guard !isTerminating, AppFeature.screenRecorder.isAvailable, !isFinishing,
              session == nil, countdown == nil, !isAwaitingMicrophone,
              !isPreparingRecording else { return false }
        guard Permissions.shared.screenRecording else {
            Permissions.shared.requestScreenRecording()
            return false
        }
        guard Permissions.shared.accessibility else {
            Permissions.shared.requestAccessibility()
            return false
        }
        guard RecorderSupport.canStart(freeBytes: RecorderTakeStore.shared.freeBytes()) else {
            reportNoSpace()
            return false
        }
        return true
    }

    func record(_ region: RecorderSupport.Region,
                audioOptions: RecorderSelectionAudioOptions) {
        guard prepareForSelection() else { return }
        let indicator = RecorderIndicator(
            onPause: { [weak self] in self?.togglePause() },
            onStop: { [weak self] in self?.stop() })
        indicator.showRegionGuide(for: region)
        self.indicator = indicator
        pendingStartGeneration &+= 1
        let generation = pendingStartGeneration
        prepareCountdown(for: region, wantsMicrophone: audioOptions.microphone,
                         generation: generation)
    }

    private func prepareCountdown(for region: RecorderSupport.Region,
                                  wantsMicrophone: Bool,
                                  generation: Int) {
        guard pendingStartIsAuthorized(generation) else { return }
        guard wantsMicrophone else {
            startCountdown(for: region, generation: generation)
            return
        }
        switch Permissions.shared.microphone {
        case .granted:
            startCountdown(for: region, generation: generation)
        case .undetermined:
            isAwaitingMicrophone = true
            Permissions.shared.requestMicrophone { [weak self] granted in
                guard let self, self.pendingStartIsAuthorized(generation) else { return }
                self.isAwaitingMicrophone = false
                if !granted {
                    QuickToolHUD.show(icon: "mic.slash",
                                      message: self.strings.microphoneUnavailableHUD)
                }
                self.startCountdown(for: region, generation: generation)
            }
        case .denied, .unknown:
            QuickToolHUD.show(icon: "mic.slash", message: strings.microphoneUnavailableHUD)
            startCountdown(for: region, generation: generation)
        }
    }

    // MARK: - Countdown

    private func startCountdown(for region: RecorderSupport.Region, generation: Int) {
        guard pendingStartIsAuthorized(generation), session == nil, !isFinishing else { return }
        let delay = ScreenshotSupport.sanitizedDelay(
            UserDefaults.standard.integer(forKey: DefaultsKey.recorderCountdown))
        guard delay > 0 else {
            beginRecording(region: region, generation: generation)
            return
        }
        countdownRemaining = delay
        tickCountdown(region: region, generation: generation)
    }

    private func tickCountdown(region: RecorderSupport.Region, generation: Int) {
        guard pendingStartIsAuthorized(generation) else { return }
        guard countdownRemaining > 0 else {
            countdown = nil
            QuickToolHUD.endCountdown(for: .recording)
            beginRecording(region: region, generation: generation)
            return
        }
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.countdown != nil, self.pendingStartGeneration == generation else { return }
            guard self.pendingStartIsAuthorized(generation) else {
                self.invalidatePendingStart()
                return
            }
            self.countdownRemaining -= 1
            self.tickCountdown(region: region, generation: generation)
        }
        countdown = work
        QuickToolHUD.showCountdown(countdownRemaining, for: .recording) { [weak self] in
            // Only this start's countdown: a late click must never stop the
            // recording it was counting down to.
            guard let self, self.countdown != nil, self.pendingStartGeneration == generation else { return }
            self.invalidatePendingStart()
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1, execute: work)
    }

    // MARK: - Recording

    private func beginRecording(region: RecorderSupport.Region, generation: Int) {
        guard pendingStartIsAuthorized(generation), session == nil,
              !isFinishing, let take = RecorderTakeStore.shared.makeTake() else {
            indicator?.hide()
            indicator = nil
            QuickToolHUD.show(icon: "record.circle", message: strings.recordFailed)
            return
        }
        let defaults = UserDefaults.standard
        let frameRate = RecorderSupport.sanitizedFrameRate(
            defaults.integer(forKey: DefaultsKey.recorderFrameRate))
        let capturesSystemAudio = defaults.bool(forKey: DefaultsKey.recorderSystemAudio)
        let capturesMicrophone = defaults.bool(forKey: DefaultsKey.recorderMicrophone)
            && Permissions.shared.microphone == .granted
        let pauseClock = RecorderPauseClock()
        isPreparingRecording = true
        RecorderWriter.prepare(url: take.videoURL, pixelSize: region.pixelSize, frameRate: frameRate,
                               capturesSystemAudio: capturesSystemAudio,
                               capturesMicrophone: capturesMicrophone, pauseClock: pauseClock) { [weak self] writer in
            guard let self, self.pendingStartIsAuthorized(generation), self.session == nil,
                  !self.isFinishing else {
                writer?.cancel()
                RecorderTakeStore.shared.delete(take)
                return
            }
            self.isPreparingRecording = false
            guard let writer else {
                self.indicator?.hide()
                self.indicator = nil
                RecorderTakeStore.shared.delete(take)
                QuickToolHUD.show(icon: "record.circle", message: self.strings.recordFailed)
                return
            }
            let session = RecorderSession(take: take, region: region, writer: writer,
                                          pauseClock: pauseClock, capturesSystemAudio: capturesSystemAudio,
                                          capturesMicrophone: capturesMicrophone)
            self.startPreparedRecording(session, frameRate: frameRate,
                                        capturesSystemAudio: capturesSystemAudio, generation: generation)
        }
    }

    private func startPreparedRecording(_ session: RecorderSession, frameRate: Int,
                                        capturesSystemAudio: Bool, generation: Int) {
        let take = session.take
        let region = session.region
        session.onUnexpectedStop = { [weak self, weak session] failure in
            guard let self, let session, self.session === session, !self.isFinishing else { return }
            if session.isAudioOnly { self.report(failure) }
            // The stream ended without being asked to. Whatever was recorded
            // is still worth keeping, so this closes the file rather than
            // throwing the take away.
            self.stop(reason: session.isAudioOnly && failure == .audioDeviceChanged
                ? self.strings.audioDeviceChangedHUD : nil, interrupted: true)
        }
        session.onMicrophoneUnavailable = { [weak self] in
            guard let self else { return }
            QuickToolHUD.show(icon: "mic.slash", message: self.strings.microphoneUnavailableHUD)
        }
        self.session = session

        // The indicator goes up BEFORE the stream is asked to start, because
        // the capture filter names the windows it leaves out and can only name
        // the ones that already exist. Everything else this app shows stays in
        // the picture.
        let indicator = indicator ?? RecorderIndicator(
            onPause: { [weak self] in self?.togglePause() },
            onStop: { [weak self] in self?.stop() })
        indicator.show(on: region.flatMap { region in NSScreen.screens.first { $0.displayID == region.displayID } },
                       tooltip: strings.indicatorTooltip,
                       pauseTooltip: strings.pauseButton,
                       resumeTooltip: strings.resumeButton,
                       stopTooltip: strings.stopButton)
        indicator.update(elapsed: RecorderSupport.elapsedLabel(seconds: 0))
        self.indicator = indicator

        Task { @MainActor [weak self] in
            guard let self else { return }
            // The selection panels have just left the screen; the stream is
            // told to start only once the window server has caught up, so the
            // first frames are of the desktop and not of a fading overlay.
            try? await Task.sleep(nanoseconds: 120_000_000)
            guard self.session === session,
                  self.pendingStartIsAuthorized(generation) else { return }
            // Recording is exempt from the screenshot visibility preference,
            // so editors and pins stay out of the stream either way.
            var chrome = Set(ScreenshotService.shared
                .protectedWindowIDsForCapture(honoursVisibilityPreference: false)
                .map(Int.init))
            chrome.formUnion(indicator.excludedWindowNumbers)
            if let number = QuickToolHUD.currentWindowNumber { chrome.insert(number) }
            let failure = await session.start(frameRate: frameRate,
                                              capturesSystemAudio: capturesSystemAudio,
                                              excludedWindowNumbers: Array(chrome))
            guard self.session === session, !self.isFinishing,
                  self.pendingStartIsAuthorized(generation) else { return }
            if let failure {
                if session.hasCapturedAudio {
                    self.report(failure)
                    self.stop(interrupted: true)
                    return
                }
                self.session = nil
                self.indicator?.hide()
                self.indicator = nil
                RecorderTakeStore.shared.delete(take)
                self.report(failure)
                return
            }
            self.recordingDidStart()
        }
    }

    private func pendingStartIsAuthorized(_ generation: Int) -> Bool {
        RecorderSupport.pendingStartIsAuthorized(
            requestGeneration: generation,
            currentGeneration: pendingStartGeneration,
            featureIsAvailable: AppFeature.screenRecorder.isAvailable)
    }

    private func invalidatePendingStart() {
        pendingStartGeneration &+= 1
        isAwaitingMicrophone = false
        isPreparingRecording = false
        isPendingAudioStart = false
        if let countdown {
            countdown.cancel()
            self.countdown = nil
            countdownRemaining = 0
            QuickToolHUD.endCountdown(for: .recording)
        }
        indicator?.hide()
        indicator = nil
    }

    private func recordingDidStart() {
        isRecording = true
        isPaused = false
        elapsedSeconds = Int(session?.elapsed(at: CACurrentMediaTime()) ?? 0)
        indicator?.update(elapsed: RecorderSupport.elapsedLabel(seconds: elapsedSeconds))
        sleepActivity = ProcessInfo.processInfo.beginActivity(
            options: .idleSystemSleepDisabled,
            reason: "Recording the screen")

        let timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            self?.tickElapsed()
        }
        timer.tolerance = 0.1
        elapsedTimer = timer
    }

    private func tickElapsed() {
        guard isRecording, let session else { return }
        elapsedSeconds = Int(session.elapsed(at: CACurrentMediaTime()))
        indicator?.update(elapsed: RecorderSupport.elapsedLabel(seconds: elapsedSeconds))
        checkDiskSpace()
    }

    func togglePause() {
        guard isRecording, let session else { return }
        let now = CACurrentMediaTime()
        if session.isPaused {
            guard session.resume(at: now) else { return }
            isPaused = false
        } else {
            guard session.pause(at: now) else { return }
            isPaused = true
        }
        elapsedSeconds = Int(session.elapsed(at: now))
        indicator?.update(elapsed: RecorderSupport.elapsedLabel(seconds: elapsedSeconds))
        indicator?.update(paused: isPaused)
    }

    /// A recording that fills the disk is a much worse failure than one that
    /// stopped early, so the free space is checked while it runs. Asking the
    /// system how much room is left has to account for purgeable files, which
    /// makes it slow enough that it can never ride the main thread: only the
    /// decision to stop comes back.
    private func checkDiskSpace() {
        guard !isCheckingDisk, let asked = session?.take.id else { return }
        isCheckingDisk = true
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let low = RecorderSupport.shouldStopForDisk(
                freeBytes: RecorderTakeStore.shared.freeBytes())
            DispatchQueue.main.async {
                guard let self else { return }
                self.isCheckingDisk = false
                // The answer belongs to the recording that asked for it: one
                // that lands late says nothing about the one running now.
                guard low, self.isRecording, self.session?.take.id == asked else { return }
                self.stop(reason: self.strings.stoppedNoSpaceHUD)
            }
        }
    }

    // MARK: - Stopping

    func stop(reason: String? = nil, interrupted: Bool = false) {
        guard Thread.isMainThread else {
            DispatchQueue.main.async { [weak self] in self?.stop(reason: reason, interrupted: interrupted) }
            return
        }
        guard let session, !isFinishing else {
            if isPreparingRecording { invalidatePendingStart() }
            return
        }
        let cancelsAudioStartup = session.isAudioOnly && !isRecording && !interrupted
        isFinishing = true
        invalidatePendingStart()
        endRecordingSurfaces()

        if session.isAudioOnly {
            pendingAudioWork.enter()
            // Quit may already be in an AppKit modal loop nested in a main-queue
            // callback, including when the user pressed Stop just before Quit.
            Task.detached(priority: .userInitiated) { [weak self, pendingAudioWork] in
                let written = await session.stop()
                RecorderWriter.onMainRunLoop {
                    defer { pendingAudioWork.leave() }
                    self?.finishStop(session, written: written, cancelsAudioStartup: cancelsAudioStartup, reason: reason)
                }
            }
        } else {
            Task { @MainActor [weak self] in
                let written = await session.stop()
                self?.finishStop(session, written: written, cancelsAudioStartup: false, reason: reason)
            }
        }
    }

    private func finishStop(_ session: RecorderSession, written: Bool,
                            cancelsAudioStartup: Bool, reason: String?) {
        func releaseSession() {
            self.session = nil
            isFinishing = false
        }
        if session.isAudioOnly { releaseSession() }
        let discardStartup = RecorderSupport.shouldDiscardCancelledAudioStartup(
            cancelled: cancelsAudioStartup, written: written, noMedia: session.finalizationFailure == .noMedia)
        if isTerminating, session.isAudioOnly {
            // A session may have received samples before its start callback
            // reached the UI. Keep the finalized private master for recovery.
            if discardStartup {
                RecorderTakeStore.shared.delete(session.take)
            } else {
                RecorderTakeStore.shared.finishAudioCapture(session.take, written: written)
            }
            return
        }
        if discardStartup {
            RecorderTakeStore.shared.delete(session.take)
        } else if written {
            if session.isAudioOnly { RecorderTakeStore.shared.finishAudioCapture(session.take, written: true) }
            let warning = session.finalizationFailure == .noMedia ? strings.audioNoMedia : nil
            deliver(session.take, audioOnly: session.isAudioOnly, reason: reason ?? warning)
        } else {
            if session.isAudioOnly {
                RecorderTakeStore.shared.finishAudioCapture(session.take, written: false)
                refreshRecoverableAudio()
            } else {
                RecorderTakeStore.shared.delete(session.take)
            }
            report(session.finalizationFailure ?? .writerFailed)
        }
        // Keep video protected through delivery, including any synchronous
        // callbacks from showing the editor or reporting a failed save.
        if !session.isAudioOnly {
            videoQuitDeadline = nil
            releaseSession()
        }
        sweepTakes()
    }

    func shouldCancelTerminationForVideo() -> Bool {
        guard RecorderSupport.shouldCancelVideoQuit(isFinishing: isFinishing,
                                                    isAudioOnly: session?.isAudioOnly,
                                                    deadline: &videoQuitDeadline) else { return false }
        QuickToolHUD.show(icon: "record.circle", message: strings.exportingLabel)
        return true
    }

    func beginTermination() -> Bool {
        isTerminating = true
        if isPendingAudioStart || countdownIsPending { invalidatePendingStart() }
        if session?.isAudioOnly == true { stop() }
        return pendingAudioWork.wait(timeout: .now()) != .success
    }

    func finishAudioBeforeTermination(_ completion: @escaping () -> Void) {
        guard pendingAudioWork.wait(timeout: .now()) != .success else {
            completion()
            return
        }
        pendingAudioWork.notify(queue: .global(qos: .userInitiated)) {
            RecorderWriter.onMainRunLoop(completion)
        }
    }

    func cancelTermination() {
        isTerminating = false
        if AppFeature.screenRecorder.isAvailable { refreshRecoverableAudio() }
    }

    private func endRecordingSurfaces() {
        isRecording = false
        isPaused = false
        elapsedTimer?.invalidate()
        elapsedTimer = nil
        if let sleepActivity {
            ProcessInfo.processInfo.endActivity(sleepActivity)
            self.sleepActivity = nil
        }
    }

    // MARK: - Output

    /// A finished recording either opens in the editor, which is where trim,
    /// sound and format are decided, or goes straight to a file for whoever
    /// only wanted the raw recording.
    private func deliver(_ take: RecorderTakeStore.Take, audioOnly: Bool, reason: String?) {
        if audioOnly {
            saveAudio(take, reason: reason)
            return
        }
        if reason == nil, UserDefaults.standard.bool(forKey: DefaultsKey.recorderOpenEditor) {
            if openEditor(with: take) { return }
        }
        saveDirect(take, reason: reason)
    }

    private func saveDirect(_ take: RecorderTakeStore.Take, reason: String?) {
        let destination = Self.saveDestination(strings: strings, fileExtension: take.videoURL.pathExtension)
        do {
            try RecorderTakeStore.shared.saveDirectly(take, to: destination)
        } catch {
            NSSound.beep()
            QuickToolHUD.show(icon: "record.circle", message: strings.recordFailed)
            openEditor(with: take)
            return
        }
        reportSavedRecording(at: destination, audioOnly: false, reason: reason)
    }

    func saveAudio(_ take: RecorderTakeStore.Take, reason: String? = nil) {
        let destination = Self.saveDestination(strings: strings, fileExtension: take.videoURL.pathExtension)
        updateAudioFile({
            try await RecorderTakeStore.shared.saveAudio(take, to: destination)
        }) { [weak self] saved in
            guard let self else { return }
            if saved {
                self.reportSavedRecording(at: destination, audioOnly: true, reason: reason)
            } else {
                NSSound.beep()
                QuickToolHUD.show(icon: "waveform", message: self.strings.audioSaveFailedHUD,
                                  showsFullMessage: true)
            }
        }
    }

    func discardAudio(_ take: RecorderTakeStore.Take) {
        updateAudioFile({
            try await RecorderTakeStore.shared.discardAudio(take)
        }) { discarded in
            if !discarded { NSSound.beep() }
        }
    }

    /// A copy, retry or deletion already accepted by the app keeps its
    /// lease until its staged files and private master have been settled.
    private func updateAudioFile(_ work: @escaping () async throws -> Void,
                                 completion: @escaping (Bool) -> Void) {
        guard !isTerminating else { return }
        pendingAudioWork.enter()
        Task.detached(priority: .utility) { [weak self, pendingAudioWork] in
            let succeeded: Bool
            do {
                try await work()
                succeeded = true
            } catch {
                succeeded = false
            }
            RecorderWriter.onMainRunLoop {
                defer { pendingAudioWork.leave() }
                guard let self, !self.isTerminating else { return }
                completion(succeeded)
                self.refreshRecoverableAudio()
            }
        }
    }

    func refreshRecoverableAudio() {
        recoveryRefresh &+= 1
        let refresh = recoveryRefresh
        Task { @MainActor [weak self] in
            let takes = await Task.detached(priority: .utility) {
                await RecorderTakeStore.shared.recoverableAudioTakes()
            }.value
            guard let self, refresh == self.recoveryRefresh else { return }
            self.recoverableAudio = takes
        }
    }

    private func reportSavedRecording(at destination: URL, audioOnly: Bool, reason: String?) {
        RecentCaptureService.shared.recordRecording(at: destination, audioOnly: audioOnly)
        let folder = destination.deletingLastPathComponent().lastPathComponent
        QuickToolHUD.show(icon: "record.circle",
                          message: reason ?? String(format: strings.savedHUDFormat, folder))
    }

    /// The configured folder when it still exists, otherwise the Desktop, with
    /// a unique dated name. Deliberately the same shape the screenshot tool
    /// uses, so both tools behave the same way about where things land.
    static func saveDestination(strings: RecorderFeatureStrings,
                                fileExtension: String) -> URL {
        let manager = FileManager.default
        var folder: URL?
        let stored = UserDefaults.standard.string(forKey: DefaultsKey.recorderSaveFolder) ?? ""
        if !stored.isEmpty {
            let expanded = (stored as NSString).expandingTildeInPath
            var isDirectory: ObjCBool = false
            if manager.fileExists(atPath: expanded, isDirectory: &isDirectory),
               isDirectory.boolValue {
                folder = URL(fileURLWithPath: expanded)
            }
        }
        let destination = folder
            ?? manager.urls(for: .desktopDirectory, in: .userDomainMask).first
            ?? manager.homeDirectoryForCurrentUser
        let name = ScreenshotSupport.fileName(prefix: strings.fileNamePrefix,
                                              date: Date(),
                                              fileExtension: fileExtension)
        let unique = ScreenshotSupport.uniqueFileName(name) { candidate in
            manager.fileExists(atPath: destination.appendingPathComponent(candidate).path)
        }
        return destination.appendingPathComponent(unique)
    }

    // MARK: - Failures

    private func report(_ failure: RecorderFailure) {
        switch failure {
        case .permissionDenied:
            Permissions.shared.requestScreenRecording()
        case .microphoneUnavailable:
            QuickToolHUD.show(icon: "mic.slash", message: strings.microphoneUnavailableHUD)
        case .noMedia:
            QuickToolHUD.show(icon: "waveform", message: strings.audioNoMedia)
        case .audioDeviceChanged:
            QuickToolHUD.show(icon: "speaker.wave.2", message: strings.audioDeviceChangedHUD)
        case .diskFull:
            reportNoSpace()
        case .noContent, .streamFailed, .writerFailed:
            QuickToolHUD.show(icon: "record.circle", message: strings.recordFailed)
        }
    }

    private func reportNoSpace() {
        let alert = NSAlert()
        alert.messageText = strings.noSpaceTitle
        alert.informativeText = strings.noSpaceMessage
        alert.alertStyle = .warning
        NSApp.activate(ignoringOtherApps: true)
        alert.runModal()
    }

    // MARK: - Retention

    private func sweepTakes() {
        // Read on the main thread, where the editors live, and handed over as
        // a value: a recording with a window on screen is never swept.
        var owned = Set(editors.map(\.takeID))
        if let session { owned.insert(session.take.id) }
        let keep = owned
        Task.detached(priority: .utility) {
            await RecorderTakeStore.shared.sweep(keeping: keep)
        }
    }
}
