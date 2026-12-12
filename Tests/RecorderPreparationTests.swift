// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit

/// Runs the production startup and cancellation methods with controlled writer
/// completions. No capture, permissions, windows or recording folders are used.
enum RecorderPreparationTests {
    enum AppFeature {
        case screenRecorder
        static var available = true
        var isAvailable: Bool { Self.available }
    }
    struct UserDefaults {
        static let standard = Self()
        func integer(forKey key: String) -> Int { 30 }
        func bool(forKey key: String) -> Bool { false }
    }
    final class ScreenCaptureService {
        static let shared = ScreenCaptureService()
        var canStartAudioCapture = true
    }
    struct Permissions {
        static let shared = Self()
        enum Grant { case granted, undetermined, denied, unknown }
        static var microphoneState = Grant.granted
        static var microphoneReplies: [(Bool) -> Void] = []
        static var screenRequests = 0
        static var accessibilityRequests = 0
        var microphone: Grant { Self.microphoneState }
        let screenRecording = true
        let accessibility = true
        func requestScreenRecording() { Self.screenRequests += 1 }
        func requestAccessibility() { Self.accessibilityRequests += 1 }
        func requestMicrophone(completion: @escaping (Bool) -> Void) {
            Self.microphoneReplies.append(completion)
        }
    }
    enum NSSound {
        static var beeps = 0
        static func beep() { beeps += 1 }
    }
    enum QuickToolHUD {
        static var messages = 0
        static func show(icon: String, message: String) { messages += 1 }
    }
    final class Indicator {
        var hidden = false
        func hide() { hidden = true }
    }
    final class RecorderTakeStore {
        enum AudioContainer: String {
            case m4a, mov
            init(systemAudio: Bool, microphone: Bool) {
                self = systemAudio && microphone ? .mov : .m4a
            }
        }
        struct Take: Equatable {
            let id = UUID()
            let videoURL: URL
        }
        static let shared = RecorderTakeStore()
        var made: [Take] = []
        var deleted: [Take] = []
        func makeTake(audioContainer: AudioContainer? = nil) -> Take? {
            let path = "/fixture/\(UUID())." + (audioContainer?.rawValue ?? "mov")
            let take = Take(videoURL: URL(fileURLWithPath: path))
            made.append(take)
            return take
        }
        func delete(_ take: Take) { deleted.append(take) }
        func freeBytes() -> Int64 { 10_000_000_000 }
    }
    final class RecorderWriter {
        static var replies: [(RecorderWriter?) -> Void] = []
        var cancelled = false
        static func prepare(url: URL, pixelSize: CGSize, audioOnly: Bool = false, frameRate: Int,
                            capturesSystemAudio: Bool, capturesMicrophone: Bool,
                            pauseClock: RecorderPauseClock,
                            completion: @escaping (RecorderWriter?) -> Void) {
            replies.append(completion)
        }
        func cancel() { cancelled = true }
    }
    final class RecorderSession {
        let take: RecorderTakeStore.Take
        let writer: RecorderWriter
        let isAudioOnly: Bool
        init(take: RecorderTakeStore.Take, region: RecorderSupport.Region?,
             writer: RecorderWriter, pauseClock: RecorderPauseClock,
             capturesSystemAudio: Bool, capturesMicrophone: Bool) {
            self.take = take
            self.writer = writer
            isAudioOnly = region == nil
        }
    }
    enum RecorderFailure { case writerFailed, microphoneUnavailable }
    class Fixture {
        var session: RecorderSession?
        var indicator: Indicator? = Indicator()
        var isRecording = false
        var isFinishing = false
        var isTerminating = false
        var isPendingAudioStart = false
        let pendingAudioWork = DispatchGroup()
        var isAwaitingMicrophone = false
        var isPreparingRecording = false
        var countdown: DispatchWorkItem?
        var pendingStartGeneration = 1
        var starts = 0
        var stops = 0
        struct Strings { let recordFailed = "failed" }
        let strings = Strings()
        func startPreparedRecording(_ session: RecorderSession, frameRate: Int,
                                    capturesSystemAudio: Bool, generation: Int) {
            self.session = session
            starts += 1
        }
        func stop() { stops += 1 }
        func refreshRecoverableAudio() {}
        func reportNoSpace() {}
        func report(_ failure: RecorderFailure) { QuickToolHUD.messages += 1 }
    }

    static func run(_ suite: TestSuite) {
        let region = RecorderSupport.Region(displayID: 1, windowID: nil,
            pixelRect: CGRect(x: 0, y: 0, width: 64, height: 64), anchorRect: .zero, scale: 1)
        func reset() {
            AppFeature.available = true
            ScreenCaptureService.shared.canStartAudioCapture = true
            Permissions.microphoneState = .granted
            Permissions.microphoneReplies = []
            Permissions.screenRequests = 0
            Permissions.accessibilityRequests = 0
            RecorderWriter.replies = []
            RecorderTakeStore.shared.made = []
            RecorderTakeStore.shared.deleted = []
            QuickToolHUD.messages = 0
            NSSound.beeps = 0
        }
        defer { reset() }

        for sources in [(true, false), (false, true), (true, true)] {
            reset()
            let audio = Service()
            audio.recordAudio(systemAudio: sources.0, microphone: sources.1)
            suite.expect(audio.hasActiveCapture && RecorderWriter.replies.count == 1,
                         "each audio source combination reserves one recording")
            RecorderWriter.replies.removeFirst()(RecorderWriter())
            suite.expect(audio.starts == 1 && Permissions.screenRequests == 0
                         && Permissions.accessibilityRequests == 0,
                         "audio admission does not invoke screen or Accessibility permission flow")
        }
        reset()
        ScreenCaptureService.shared.canStartAudioCapture = false
        let occupied = Service()
        occupied.recordAudio(systemAudio: true, microphone: false)
        suite.expect(!occupied.hasActiveCapture && RecorderTakeStore.shared.made.isEmpty
                     && NSSound.beeps == 1 && QuickToolHUD.messages == 0,
                     "a busy chooser rejects the settings audio action audibly without replacing its countdown HUD")
        ScreenCaptureService.shared.canStartAudioCapture = true
        occupied.recordAudio(systemAudio: true, microphone: false)
        suite.expect(occupied.hasActiveCapture && RecorderWriter.replies.count == 1 && NSSound.beeps == 1,
                     "the same settings action can start immediately after capture releases admission")

        reset()
        let active = Service()
        active.recordAudio(systemAudio: true, microphone: false)
        RecorderWriter.replies.removeFirst()(RecorderWriter())
        active.isRecording = true
        let previousTake = active.activeAudioTakeID!
        active.isRecording = false
        active.session = nil
        active.recordAudio(systemAudio: true, microphone: false)
        RecorderWriter.replies.removeFirst()(RecorderWriter())
        active.isRecording = true
        let currentTake = active.activeAudioTakeID!
        active.stopAudioRecording(takeID: previousTake)
        suite.expect(active.stops == 0 && currentTake != previousTake,
                     "the retained stop request cannot stop a later audio take")
        active.stopAudioRecording(takeID: currentTake)
        suite.expect(active.stops == 1, "the current take accepts its own stop request")

        reset()
        let noSources = Service()
        noSources.recordAudio(systemAudio: false, microphone: false)
        suite.expect(!noSources.hasActiveCapture && RecorderTakeStore.shared.made.isEmpty,
                     "no selected audio sources never allocates a take")

        reset()
        Permissions.microphoneState = .denied
        let denied = Service()
        denied.recordAudio(systemAudio: false, microphone: true)
        suite.expect(!denied.hasActiveCapture && RecorderTakeStore.shared.made.isEmpty
                     && QuickToolHUD.messages == 1, "denied microphone fails before capture or file creation")

        reset()
        Permissions.microphoneState = .undetermined
        let permission = Service()
        permission.recordAudio(systemAudio: false, microphone: true)
        suite.expect(permission.hasActiveCapture && permission.stopOrCancelActiveCapture(),
                     "a pending audio permission request can be cancelled")
        Permissions.microphoneState = .granted
        Permissions.microphoneReplies.removeFirst()(true)
        suite.expect(permission.starts == 0 && RecorderTakeStore.shared.made.isEmpty,
                     "a permission granted after Cancel cannot restart audio capture")

        reset()
        let audioCancelled = Service()
        audioCancelled.recordAudio(systemAudio: true, microphone: true)
        _ = audioCancelled.stopOrCancelActiveCapture()
        let lateAudio = RecorderWriter()
        RecorderWriter.replies.removeFirst()(lateAudio)
        suite.expect(lateAudio.cancelled && audioCancelled.starts == 0
                     && RecorderTakeStore.shared.deleted == RecorderTakeStore.shared.made,
                     "audio writer prepared after Cancel is discarded and cleaned")

        reset()
        Permissions.microphoneState = .undetermined
        let quittingPermission = Service()
        quittingPermission.recordAudio(systemAudio: false, microphone: true)
        suite.expect(!quittingPermission.beginTermination() && !quittingPermission.hasActiveCapture,
                     "quit invalidates a permission prompt without waiting for the user")
        Permissions.microphoneState = .granted
        Permissions.microphoneReplies.removeFirst()(true)
        quittingPermission.recordAudio(systemAudio: false, microphone: true)
        suite.expect(RecorderWriter.replies.isEmpty && RecorderTakeStore.shared.made.isEmpty,
                     "neither a late permission grant nor a new recording can start while quitting")
        quittingPermission.cancelTermination()
        quittingPermission.recordAudio(systemAudio: false, microphone: true)
        suite.expect(RecorderWriter.replies.count == 1, "a cancelled quit reopens audio recording admission")
        RecorderWriter.replies.removeFirst()(nil)

        reset()
        let quittingWriter = Service()
        quittingWriter.recordAudio(systemAudio: true, microphone: false)
        suite.expect(quittingWriter.beginTermination(), "quit waits for an already allocated audio writer")
        var audioDrained = false
        quittingWriter.finishAudioBeforeTermination { audioDrained = true }
        suite.expect(!audioDrained, "quit has not completed before the outstanding preparation callback")
        let preparedAfterQuit = RecorderWriter()
        RecorderWriter.replies.removeFirst()(preparedAfterQuit)
        let deadline = Date().addingTimeInterval(2)
        while !audioDrained && Date() < deadline {
            _ = RunLoop.current.run(mode: .modalPanel, before: Date().addingTimeInterval(0.005))
        }
        suite.expect(audioDrained && preparedAfterQuit.cancelled && quittingWriter.starts == 0
                     && RecorderTakeStore.shared.deleted == RecorderTakeStore.shared.made,
                     "the late writer is cancelled and cleaned before the modal termination barrier finishes")

        let saving = Service()
        let started = DispatchSemaphore(value: 0)
        let release = DispatchSemaphore(value: 0)
        var showedCompletion = false
        saving.updateAudioFile({
            started.signal()
            _ = release.wait(timeout: .now() + 4)
        }, completion: { _ in showedCompletion = true })
        suite.expect(started.wait(timeout: .now() + 2) == .success && saving.beginTermination(),
                     "quit waits for a save or discard already writing the audio file")
        var savedBeforeQuit = false
        saving.finishAudioBeforeTermination { savedBeforeQuit = true }
        suite.expect(!savedBeforeQuit, "the quit reply cannot precede the pending file operation")
        release.signal()
        let saveDeadline = Date().addingTimeInterval(2)
        while !savedBeforeQuit && Date() < saveDeadline {
            _ = RunLoop.current.run(mode: .modalPanel, before: Date().addingTimeInterval(0.005))
        }
        suite.expect(savedBeforeQuit && !showedCompletion,
                     "quit waits for file publication without presenting its completion UI")

        reset()
        let accepted = Service()
        accepted.beginRecording(region: region, generation: 1)
        suite.expect(accepted.hasActiveCapture && !accepted.prepareForSelection()
                     && accepted.session == nil && accepted.starts == 0,
                     "writer preparation reserves capture without starting it or admitting a second selection")
        let writer = RecorderWriter()
        RecorderWriter.replies.removeFirst()(writer)
        suite.expect(accepted.starts == 1 && accepted.session?.writer === writer
                     && !accepted.isPreparingRecording && RecorderTakeStore.shared.deleted.isEmpty,
                     "an authorized prepared writer starts exactly one recording")

        reset()
        let cancelled = Service()
        let guide = cancelled.indicator!
        cancelled.beginRecording(region: region, generation: 1)
        suite.expect(cancelled.stopOrCancelActiveCapture() && !cancelled.hasActiveCapture
                     && guide.hidden && cancelled.prepareForSelection(),
                     "the capture toggle cancels preparation and releases its guide and admission")
        let abandoned = RecorderWriter()
        RecorderWriter.replies.removeFirst()(abandoned)
        suite.expect(cancelled.starts == 0 && abandoned.cancelled
                     && RecorderTakeStore.shared.deleted == RecorderTakeStore.shared.made,
                     "a writer completed after cancellation is discarded with its take")

        reset()
        let replaced = Service()
        replaced.beginRecording(region: region, generation: 1)
        replaced.invalidatePendingStart()
        replaced.beginRecording(region: region, generation: replaced.pendingStartGeneration)
        let stale = RecorderWriter()
        RecorderWriter.replies.removeFirst()(stale)
        suite.expect(replaced.isPreparingRecording && replaced.starts == 0 && stale.cancelled,
                     "an old completion does not clear the newer preparation")
        RecorderWriter.replies.removeFirst()(RecorderWriter())
        suite.expect(replaced.starts == 1 && RecorderTakeStore.shared.deleted.count == 1,
                     "the newer request still starts after an older writer is discarded")

        reset()
        let disabled = Service()
        disabled.beginRecording(region: region, generation: 1)
        AppFeature.available = false
        let unavailable = RecorderWriter()
        RecorderWriter.replies.removeFirst()(unavailable)
        suite.expect(disabled.starts == 0 && unavailable.cancelled
                     && RecorderTakeStore.shared.deleted.count == 1,
                     "a disabled feature cannot start after encoder preparation completes")

        reset()
        let failed = Service()
        failed.beginRecording(region: region, generation: 1)
        RecorderWriter.replies.removeFirst()(nil)
        suite.expect(!failed.hasActiveCapture && failed.starts == 0 && failed.indicator == nil
                     && RecorderTakeStore.shared.deleted.count == 1 && QuickToolHUD.messages == 1,
                     "failed preparation releases its take and UI and reports failure once")
    }
}
