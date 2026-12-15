// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// Where the controller gets the microphone recorder, the speech engines and
/// the correction pass. Each is built only when a dictation needs it and only
/// through these closures, so the controller and its tests never name a
/// concrete engine, and plugging one in is a change to `live` alone.
///
/// A nil answer is reported to the user, never a crash: no recorder reads as
/// `DictationError.noInputDevice`, no engine as `.engineUnavailable`, and no
/// corrector simply skips the correction pass.
struct DictationControllerComponents {
    /// A new recorder for one dictation; it is dropped when the dictation ends.
    var makeRecorder: @MainActor () -> DictationAudioRecording?
    /// The engine for a kind, configured from preferences (the Whisper model
    /// in `whisperModelID`). The session keeps it between dictations and asks
    /// again only when the kind or the model changes. A missing model is the
    /// engine's to report through `availability()` as `.noModelSelected` or
    /// `.modelMissing`.
    var makeEngine: @MainActor (DictationEngineKind, DictationPreferences) -> DictationEngine?
    /// Asked once per session, the first time a correction is wanted.
    var makeCorrector: @MainActor () -> DictationTextCorrector?

    /// Nothing can be built: every dictation ends with a clear error.
    static let unavailable = DictationControllerComponents(
        makeRecorder: { nil },
        makeEngine: { _, _ in nil },
        makeCorrector: { nil })

    /// The app's real parts. Integration point: fill each closure with the
    /// concrete type once it is on this branch, for example
    ///
    ///     makeRecorder: { DictationAudioRecorderAdapter() },
    ///     makeEngine: { kind, _ in
    ///         switch kind {
    ///         case .apple: return AppleSpeechEngine.shared
    ///         case .whisper: return WhisperEngine(modelLookup: {
    ///             WhisperModelLookup.resolve(
    ///                 modelID: DictationPreferences.load().whisperModelID,
    ///                 installedFileURL: { WhisperModelStore.shared.modelURL(for: $0) })
    ///         })
    ///         }
    ///     },
    ///     makeCorrector: { FoundationModelsCorrector.shared }
    ///
    /// where the adapter forwards `DictationAudioRecorder` (which takes
    /// `maxDuration`, publishes `inputLevel` and reports `onAutoStop`) to
    /// `DictationAudioRecording`.
    static let live = DictationControllerComponents.unavailable
}
