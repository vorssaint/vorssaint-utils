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
        static var delay = 3
        func integer(forKey key: String) -> Int { key == DefaultsKey.recorderCountdown ? Self.delay : 30 }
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
        static var countdownEnds = 0
        static var cancel: (() -> Void)?
        static var ticks: [Int] = []
        static func showCountdown(_ value: Int, for tool: ScreenCaptureTool, onCancel: @escaping () -> Void) {
            ticks.append(value)
            cancel = onCancel
            if ScreenshotCountdownTests.QuickToolHUD.usePanel {
                ScreenshotCountdownTests.LiveHUD.showCountdown(value, for: tool, onCancel: onCancel)
            }
        }
        static func show(icon: String, message: String) { messages += 1 }
        static func endCountdown(for tool: ScreenCaptureTool) {
            countdownEnds += 1
            if ScreenshotCountdownTests.QuickToolHUD.usePanel {
                ScreenshotCountdownTests.LiveHUD.endCountdown(for: tool)
            }
        }
    }
    struct RecorderSelectionAudioOptions {
        let microphone: Bool
    }
    typealias RecorderIndicator = Indicator
    final class Indicator {
        var hidden = false
        init(onPause: @escaping () -> Void = {}, onStop: @escaping () -> Void = {}) {}
        func showRegionGuide(for region: RecorderSupport.Region) {}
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
        var countdownRemaining = 0
        var pendingStartGeneration = 1
        var starts = 0
        var stops = 0
        struct Strings {
            let recordFailed = "failed"
            let microphoneUnavailableHUD = "unavailable"
        }
        let strings = Strings()
        func startPreparedRecording(_ session: RecorderSession, frameRate: Int,
                                    capturesSystemAudio: Bool, generation: Int) {
            self.session = session
            starts += 1
        }
        func stop() { stops += 1 }
        func toggle() { starts += 1 }
        func togglePause() {}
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
            QuickToolHUD.countdownEnds = 0
            QuickToolHUD.cancel = nil
            QuickToolHUD.ticks = []
            UserDefaults.delay = 3
        }
        defer { reset() }

        checkQuitDuringVideoDelivery(suite)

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
        suite.expect(!permission.countdownIsPending, "an audio-only prompt does not reserve a video countdown")
        suite.expect(permission.hasActiveCapture && permission.stopOrCancelActiveCapture(),
                     "a pending audio permission request can be cancelled")
        Permissions.microphoneState = .granted
        Permissions.microphoneReplies.removeFirst()(true)
        suite.expect(permission.starts == 0 && RecorderTakeStore.shared.made.isEmpty,
                     "a permission granted after Cancel cannot restart audio capture")

        reset()
        let command = Service()
        command.recordAudio(systemAudio: true, microphone: false)
        RecorderWriter.replies.removeFirst()(RecorderWriter())
        command.isRecording = true
        command.runVideoCommand(takeID: nil, pendingStart: nil)
        suite.expect(command.stops == 0 && command.starts == 1,
                     "a delayed idle video action never stops or replaces active audio")
        command.session = nil
        command.isRecording = false
        command.runVideoCommand(takeID: UUID(), pendingStart: nil)
        suite.expect(command.stops == 0 && command.starts == 1,
                     "a stale video Stop cannot open a new chooser")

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

        reset()
        let counting = Service()
        let countdownGuide = counting.indicator!
        let clock = ScreenshotCountdownTests.Clock.main
        counting.prepareCountdown(for: region, wantsMicrophone: false, generation: 1)
        let firstCancel = QuickToolHUD.cancel
        suite.expect(counting.countdownIsPending, "a recording that is counting down holds the countdown")
        suite.expect(counting.stopOrCancelActiveCapture() && counting.countdown == nil
                     && countdownGuide.hidden && QuickToolHUD.countdownEnds == 1 && counting.prepareForSelection(),
                     "cancelling a start during its countdown takes the countdown off screen with its guide")
        counting.indicator = Indicator()
        counting.prepareCountdown(for: region, wantsMicrophone: false, generation: counting.pendingStartGeneration)
        firstCancel?()
        clock.advance()
        suite.expect(counting.countdownIsPending && QuickToolHUD.ticks == [3, 3, 2]
                     && QuickToolHUD.countdownEnds == 1 && counting.indicator?.hidden == false,
                     "an old click and queued tick cannot cancel or advance the next countdown")
        let cancel = QuickToolHUD.cancel
        cancel?()
        cancel?()
        for _ in 0..<3 { clock.advance() }
        suite.expect(!counting.hasActiveCapture && counting.indicator == nil && QuickToolHUD.countdownEnds == 2
                     && RecorderWriter.replies.isEmpty && RecorderTakeStore.shared.made.isEmpty,
                     "cancelling twice removes one guide and never prepares a recording")

        reset()
        let completed = Service()
        completed.prepareCountdown(for: region, wantsMicrophone: false, generation: 1)
        let lateCancel = QuickToolHUD.cancel
        for _ in 0..<3 { clock.advance() }
        lateCancel?()
        suite.expect(QuickToolHUD.ticks == [3, 2, 1] && QuickToolHUD.countdownEnds == 1
                     && completed.isPreparingRecording && !completed.countdownIsPending
                     && RecorderWriter.replies.count == 1,
                     "expiry removes the HUD and a late click cannot cancel preparation")
        RecorderWriter.replies.removeFirst()(RecorderWriter())
        lateCancel?()
        suite.expect(completed.starts == 1 && completed.session != nil && completed.indicator?.hidden == false
                     && completed.pendingStartGeneration == 1 && QuickToolHUD.countdownEnds == 1,
                     "a stale countdown callback leaves a started session and indicator intact")

        reset()
        let immediate = Service()
        UserDefaults.delay = 0
        immediate.prepareCountdown(for: region, wantsMicrophone: false, generation: 1)
        suite.expect(immediate.isPreparingRecording && QuickToolHUD.ticks.isEmpty && QuickToolHUD.countdownEnds == 0,
                     "zero delay begins preparation without claiming or ending a countdown")
        RecorderWriter.replies.removeFirst()(RecorderWriter())

        reset()
        let prompted = Service()
        Permissions.microphoneState = .undetermined
        prompted.prepareCountdown(for: region, wantsMicrophone: true, generation: 1)
        suite.expect(prompted.countdownIsPending && QuickToolHUD.ticks.isEmpty && prompted.stopOrCancelActiveCapture(),
                     "video can cancel its pending start while the permission reply is pending")
        prompted.prepareCountdown(for: region, wantsMicrophone: false, generation: prompted.pendingStartGeneration)
        Permissions.microphoneReplies.removeFirst()(true)
        suite.expect(QuickToolHUD.ticks == [3] && !prompted.beginTermination() && !prompted.countdownIsPending
                     && !prompted.prepareForSelection() && QuickToolHUD.countdownEnds == 1,
                     "a stale prompt cannot restart a countdown and quitting cancels the current one")
        clock.advance()
        suite.expect(clock.pending.isEmpty && RecorderTakeStore.shared.made.isEmpty,
                     "no queued start survives termination")

        reset()
        let switchedOff = Service()
        switchedOff.prepareCountdown(for: region, wantsMicrophone: false, generation: 1)
        AppFeature.available = false
        clock.advance()
        suite.expect(!switchedOff.hasActiveCapture && switchedOff.indicator == nil
                     && QuickToolHUD.countdownEnds == 1 && RecorderTakeStore.shared.made.isEmpty,
                     "a disabled recorder releases the countdown even before preferences finish syncing")

        reset()
        let preparing = Service()
        preparing.beginRecording(region: region, generation: 1)
        preparing.invalidatePendingStart()
        suite.expect(!counting.countdownIsPending && !preparing.countdownIsPending,
                     "a cancelled countdown and a start past its countdown leave the countdown free")
        suite.expect(QuickToolHUD.countdownEnds == 0,
                     "cancelling a start that has no countdown leaves the countdown panel alone")
        RecorderWriter.replies.removeFirst()(RecorderWriter())

        for order in StartOrder.allCases {
            reset()
            checkOverlap(order, region: region, suite: suite)
        }
    }

    // Exercise the delegate's real quit decision using the same inert AppKit,
    // Finder and restart fixtures as the audio termination tests.
    private static func checkQuitDuringVideoDelivery(_ suite: TestSuite) {
        typealias Quit = CommandBarTerminationContract
        let host = Quit.Host()
        let app = Quit.Application()
        let recorder = Quit.Recorder.shared
        let runtime = Quit.Runtime.shared
        let closing = Quit.Finder.closing
        defer {
            Quit.Recorder.shared = recorder
            Quit.Runtime.shared = runtime
            Quit.Finder.closing = closing
        }
        func beginVideoStop() -> Quit.Recorder {
            Quit.Finder.closing = false
            Quit.Runtime.shared = Quit.Runtime()
            let video = Quit.Recorder()
            video.phase = .finishingVideo
            Quit.Recorder.shared = video
            return video
        }

        let video = beginVideoStop()
        let start = video.now
        for seconds in [0, 1, 12, 19] {
            video.now = start + .seconds(seconds)
            Quit.Runtime.shared.relaunchRequested = seconds > 0
            suite.expect(host.applicationShouldTerminate(app) == .terminateCancel
                         && !Quit.Runtime.shared.relaunchRequested && Quit.Runtime.shared.preparationCount == 0
                         && !video.closing && !Quit.Finder.closing
                         && !host.terminationPreparationPending && app.replies.isEmpty,
                         "quit during video delivery cancels any restart without starting shutdown")
        }
        video.now = start + .seconds(20)
        suite.expect(host.applicationShouldTerminate(app) == .terminateNow
                     && Quit.Runtime.shared.preparationCount == 1 && app.replies.isEmpty,
                     "a fresh quit can interrupt a stalled video at twenty awake seconds")

        let next = beginVideoStop()
        host.quittingForBundleChange = true
        Quit.Runtime.shared.relaunchAllowed = false
        suite.expect(host.applicationShouldTerminate(app) == .terminateCancel
                     && Quit.Runtime.shared.preparationCount == 1 && next.videoQuitDeadline == nil
                     && !next.closing && !Quit.Finder.closing,
                     "a committed bundle change skips only the video delay and can still be refused")
        Quit.Runtime.shared.relaunchAllowed = true
        suite.expect(host.applicationShouldTerminate(app) == .terminateCancel
                     && Quit.Runtime.shared.preparationCount == 1 && !next.closing && !Quit.Finder.closing,
                     "a refused bundle change cannot bypass protection on a normal quit")
        next.phase = .idle
        suite.expect(host.applicationShouldTerminate(app) == .terminateNow
                     && Quit.Runtime.shared.preparationCount == 2 && app.replies.isEmpty,
                     "a fresh quit after delivery proceeds normally")

        let updating = beginVideoStop()
        host.quittingForBundleChange = true
        suite.expect(host.applicationShouldTerminate(app) == .terminateNow
                     && updating.closing && Quit.Finder.closing && updating.videoQuitDeadline == nil,
                     "an installer waiting for exit can proceed during video delivery")
    }

    private enum StartOrder: CaseIterable { case beforeRecord, duringPrompt, duringCountdown }

    private static func checkOverlap(_ order: StartOrder, region: RecorderSupport.Region, suite: TestSuite) {
        typealias Capture = ScreenshotCountdownTests
        _ = NSApplication.shared
        let clock = Capture.Clock.main
        let screenshot = Capture.ScreenshotService.shared
        let before = screenshot.captures
        let recorder = Service()
        let original = Capture.screen
        Capture.defaults.set(3, forKey: DefaultsKey.screenshotDelay)
        Capture.QuickToolHUD.usePanel = true
        defer {
            _ = Capture.ScreenCaptureService.shared.cancelCountdownIfActive()
            recorder.invalidatePendingStart()
            Capture.QuickToolHUD.usePanel = false
            clock.advance()
            Capture.screen = original
            Capture.defaults.removePersistentDomain(forName: Capture.suiteName)
        }
        Capture.ScreenshotSelectionController.isSessionOnScreen = true
        screenshot.captureFullScreen()
        Capture.ScreenshotSelectionController.isSessionOnScreen = false
        suite.expect(clock.pending.isEmpty, "a full-screen press cannot interrupt an on-screen selection")
        if order == .beforeRecord { screenshot.captureFullScreen() }
        if order == .duringPrompt { Permissions.microphoneState = .undetermined }
        recorder.record(region, audioOptions: RecorderSelectionAudioOptions(microphone: order == .duringPrompt))
        if order != .beforeRecord { screenshot.captureFullScreen() }
        if order == .duringPrompt {
            suite.expect(recorder.isAwaitingMicrophone && Capture.LiveHUD.countdowns[.screenshot] != nil,
                         "a pending microphone reply leaves the delayed screenshot available")
            Permissions.microphoneState = .granted
            Permissions.microphoneReplies.removeFirst()(true)
        }
        guard let photo = Capture.LiveHUD.countdowns[.screenshot]?.panel,
              let video = Capture.LiveHUD.countdowns[.recording]?.panel else {
            suite.expect(false, "both pending actions have a countdown")
            return
        }
        Capture.screen.origin.x -= 1600
        clock.advance()
        clock.advance()
        RunLoop.main.run(until: Date().addingTimeInterval(0.08))
        suite.expect(photo.isVisible && video.isVisible && !photo.frame.intersects(video.frame)
                     && photo.frame.midX == Capture.screen.midX && video.frame.midX == Capture.screen.midX
                     && Set(Capture.LiveHUD.currentCountdownWindowNumbers) == [photo.windowNumber, video.windowNumber],
                     "two separate buttons follow the new display and both are excluded from capture")
        let cancelVideo = order != .beforeRecord
        Capture.click(NSPoint(x: 41, y: 41), in: cancelVideo ? video : photo)
        suite.expect(video.isVisible == !cancelVideo && photo.isVisible == cancelVideo,
                     "a last-second click retires only the requested countdown")
        clock.advance()
        suite.expect(clock.pending.isEmpty && Capture.LiveHUD.countdowns.isEmpty
                     && screenshot.captures == before + (cancelVideo ? 1 : 0)
                     && RecorderWriter.replies.count == (cancelVideo ? 0 : 1),
                     "only the uncancelled action reaches capture or writer preparation")
        if let reply = RecorderWriter.replies.first { reply(RecorderWriter()) }
    }
}
