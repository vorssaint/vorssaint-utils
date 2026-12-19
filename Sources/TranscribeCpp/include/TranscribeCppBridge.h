// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint
#ifndef TRANSCRIBE_CPP_BRIDGE_H
#define TRANSCRIBE_CPP_BRIDGE_H
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

/// A loaded speech model with one transcription session. Not thread-safe: use it from one
/// thread at a time, and free it only when no transcription is running.
typedef struct TranscribeCppModel TranscribeCppModel;
typedef struct TranscribeCppCancelToken TranscribeCppCancelToken;

typedef enum {
    TranscribeCppStatusOK = 0,
    TranscribeCppStatusInvalidArgument = 1,
    TranscribeCppStatusFailed = 2,
    TranscribeCppStatusCancelled = 3,
    TranscribeCppStatusOutOfMemory = 4,
    /// The audio is longer than the model takes in one run; split it.
    TranscribeCppStatusInputTooLong = 5,
    /// The decode stopped early (budget reached or repeating itself); the text is partial.
    TranscribeCppStatusOutputTruncated = 6,
    TranscribeCppStatusUnsupportedLanguage = 7,
} TranscribeCppStatus;

typedef struct {
    /// Transcribes without a language hint (`language` NULL) and reports what it heard.
    bool supportsLanguageDetection;
    /// Chunks long audio itself (Whisper); other models take bounded pieces.
    bool supportsLongForm;
    /// Takes the custom dictionary as `vocabulary`.
    bool supportsVocabulary;
    bool supportsStreaming;
    /// The longest audio one run takes, in ms; 0 when unbounded.
    int64_t maxAudioMilliseconds;
    /// Count of `TranscribeCppModelLanguage` entries.
    int32_t languageCount;
} TranscribeCppModelInfo;

typedef struct {
    /// One of the model's own language codes, or NULL for none (detection, or the model's default).
    const char *language;
    /// Terms the model should favor, most important first; ignored when unsupported.
    const char *const *vocabulary;
    int32_t vocabularyCount;
    const TranscribeCppCancelToken *cancelToken;
} TranscribeCppOptions;

const char *TranscribeCppVersion(void);
void TranscribeCppClearUnsafeEnvironment(void);
/// Drops the library's and ggml's log output. Call once, before loading a model.
void TranscribeCppSilenceLogs(void);
bool TranscribeCppHasGPUBackend(void);

/// Loads a GGUF model, on the GPU when `useGPU` (falling back to the CPU when that fails).
/// NULL when the file can't be loaded as a speech model.
TranscribeCppModel *TranscribeCppModelLoad(const char *path, bool useGPU, int32_t threadCount);
void TranscribeCppModelFree(TranscribeCppModel *model);
TranscribeCppModelInfo TranscribeCppModelGetInfo(const TranscribeCppModel *model);
/// The model's language code at `index`, owned by the model; NULL when out of range.
const char *TranscribeCppModelLanguage(const TranscribeCppModel *model, int32_t index);
/// "metal", "cpu", ...; owned by the model.
const char *TranscribeCppModelBackend(const TranscribeCppModel *model);

TranscribeCppCancelToken *TranscribeCppCancelTokenCreate(void);
void TranscribeCppCancelTokenCancel(TranscribeCppCancelToken *token);
void TranscribeCppCancelTokenFree(TranscribeCppCancelToken *token);

/// Transcribes 16 kHz mono float samples. On OK and OutputTruncated, `*text` holds the
/// transcript and `*detectedLanguage` the language the model heard (NULL when it didn't say or
/// a language was given); free both with `TranscribeCppFreeText`.
TranscribeCppStatus TranscribeCppTranscribe(TranscribeCppModel *model, const float *samples,
    size_t sampleCount, TranscribeCppOptions options, char **text, char **detectedLanguage);
void TranscribeCppFreeText(char *text);

/// A live transcription on its own session of a loaded model, for a preview while recording.
/// Not thread-safe: use it from the thread that uses its model, and free it before the model.
typedef struct TranscribeCppStream TranscribeCppStream;

/// Opens a stream when the model streams (`supportsStreaming`); NULL otherwise. `language` as in
/// `TranscribeCppOptions` (a language the model doesn't list falls back to none). `cancelToken`
/// may be NULL and must outlive the stream.
TranscribeCppStream *TranscribeCppStreamBegin(TranscribeCppModel *model, const char *language,
    const TranscribeCppCancelToken *cancelToken);
/// Feeds 16 kHz mono float samples. When the visible text changed, `*text` holds the stable text
/// followed by the tentative tail; free it with `TranscribeCppFreeText`. Any status other than OK
/// ends the stream: free it.
TranscribeCppStatus TranscribeCppStreamFeed(TranscribeCppStream *stream, const float *samples,
    size_t sampleCount, char **text);
void TranscribeCppStreamFree(TranscribeCppStream *stream);

#ifdef __cplusplus
}
#endif
#endif
