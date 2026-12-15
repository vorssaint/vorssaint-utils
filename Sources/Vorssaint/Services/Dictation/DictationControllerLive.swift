// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Combine
import Foundation

extension DictationControllerComponents {
    /// The app's real parts: the default microphone, Apple's speech engine or
    /// the Whisper engine, and Apple's on-device correction pass.
    static let live = DictationControllerComponents(
        makeRecorder: {
            guard DictationAudioRecorder.hasInputDevice() else { return nil }
            return DictationAudioRecorderAdapter()
        },
        makeEngine: { kind, _ in
            switch kind {
            case .apple: return AppleSpeechEngine.shared
            case .whisper: return DictationLiveEngines.whisper
            }
        },
        makeCorrector: { FoundationModelsCorrector.shared })
}

/// The engines the app keeps for the whole run. Each holds nothing until it
/// is prepared or transcribes, and lets go of its model in `unload`.
enum DictationLiveEngines {
    /// One Whisper engine for every model: it reads the selected model from
    /// preferences on each call and swaps the loaded model when it changes.
    static let whisper = WhisperEngine(installedFileURL: { WhisperModelFiles.installedURL(forModelID: $0) })

    /// Loads the selected Whisper model ahead of the first dictation, so the
    /// model read and the one-time Metal setup do not delay it. Does nothing
    /// unless Whisper is the engine and its model is on disk. The engine
    /// frees the model again after its idle delay when nothing uses it.
    static func prepare(for preferences: DictationPreferences) {
        guard preferences.engine == .whisper,
              WhisperModelFiles.installedURL(forModelID: preferences.whisperModelID) != nil
        else { return }
        Task.detached(priority: .utility) { try? await whisper.prepare() }
    }

    /// Stops all optional work behind Dictation when it is switched off or
    /// the app quits: model downloads, Apple's speech model install, and any
    /// loaded model.
    @MainActor
    static func releaseAll() {
        WhisperModelStore.shared.cancelAllDownloads()
        AppleSpeechEngine.shared.cancelInstall()
        whisper.unload()
        AppleSpeechEngine.shared.unload()
    }
}

/// Hands `DictationAudioRecorder` to the session as a `DictationAudioRecording`.
/// The recorder takes its time limit when it is made and reports its meter
/// through `inputLevel` and an automatic end through `onAutoStop`, so each
/// `start` makes a recorder with the session's limit and forwards those.
final class DictationAudioRecorderAdapter: DictationAudioRecording, @unchecked Sendable {
    private let lock = NSLock()
    // Guarded by `lock`.
    private var recorder: DictationAudioRecorder?
    private var levelSubscription: AnyCancellable?
    private var cancelled = false

    func start(maxDuration: TimeInterval,
               levelHandler: @escaping @Sendable (Float) -> Void,
               endedHandler: @escaping @Sendable () -> Void) async throws {
        let recorder = DictationAudioRecorder(maxDuration: maxDuration)
        recorder.onAutoStop = { _ in endedHandler() }
        // `inputLevel` is already smoothed and scaled for a meter, and is
        // published on the main thread.
        let subscription = recorder.$inputLevel.dropFirst().removeDuplicates().sink { levelHandler($0) }
        let refused = lock.withLock { () -> Bool in
            guard !cancelled else { return true }
            self.recorder = recorder
            levelSubscription = subscription
            return false
        }
        if refused {
            subscription.cancel()
            throw DictationError.cancelled
        }
        try await recorder.start()
        // A `cancel` that arrived while the microphone was opening.
        if lock.withLock({ cancelled }) {
            recorder.cancel()
            throw DictationError.cancelled
        }
    }

    func stop() async throws -> DictationAudio {
        guard let recorder = lock.withLock({ cancelled ? nil : recorder }) else {
            throw DictationError.cancelled
        }
        let audio = await recorder.stop()
        lock.withLock { levelSubscription = nil }
        return audio
    }

    func cancel() {
        let (recorder, subscription) = lock.withLock { () -> (DictationAudioRecorder?, AnyCancellable?) in
            cancelled = true
            defer {
                self.recorder = nil
                levelSubscription = nil
            }
            return (self.recorder, levelSubscription)
        }
        subscription?.cancel()
        recorder?.cancel()
    }
}
