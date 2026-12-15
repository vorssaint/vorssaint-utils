// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint
#ifndef WHISPER_CPP_BRIDGE_H
#define WHISPER_CPP_BRIDGE_H
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

// The small C surface Swift sees of the vendored whisper.cpp. Keeping ggml's
// and whisper's own headers out of the Swift module means an upstream update
// only touches WhisperCppBridge.cpp, and nothing here allocates on the Swift
// side's behalf except the transcript, which the caller frees.

#ifdef __cplusplus
extern "C" {
#endif

typedef struct WhisperCppModel WhisperCppModel;

/// A flag another thread raises to stop a transcription early.
typedef struct WhisperCppCancelToken WhisperCppCancelToken;

typedef enum {
    WhisperCppStatusOK = 0,
    /// The arguments were unusable (no samples, no model, no output pointer).
    WhisperCppStatusInvalidArgument = 1,
    /// whisper_full failed for a reason other than cancellation.
    WhisperCppStatusFailed = 2,
    /// The cancel flag was raised while decoding.
    WhisperCppStatusCancelled = 3,
    WhisperCppStatusOutOfMemory = 4,
} WhisperCppStatus;

/// The vendored whisper.cpp release, such as "1.9.6".
const char *WhisperCppVersion(void);

/// ggml's description of the CPU features and backends compiled in.
const char *WhisperCppSystemInfo(void);

/// Removes the environment variables that would make ggml or whisper.cpp
/// run or load code from outside the app (a debugger on abort, a backend
/// library, an encoder folder). Runs on its own when the app is loaded,
/// before any ggml call; callable again, for tests.
void WhisperCppClearUnsafeEnvironment(void);

/// Drops whisper.cpp's and ggml's log lines (they print model paths and
/// timings to stderr by default). Idempotent.
void WhisperCppSilenceLogs(void);

/// Whether a Metal backend is compiled in.
bool WhisperCppHasGPUBackend(void);

/// Loads a ggml model file. Returns NULL when the file is missing, is not a
/// ggml Whisper model, or cannot be allocated. `useGPU` asks for Metal when
/// it is compiled in; whisper.cpp falls back to the CPU on its own.
WhisperCppModel *WhisperCppModelLoad(const char *path, bool useGPU);

void WhisperCppModelFree(WhisperCppModel *model);

/// False for the English-only ".en" models.
bool WhisperCppModelIsMultilingual(const WhisperCppModel *model);

/// Whether whisper knows a language code such as "en" or "it".
bool WhisperCppLanguageIsKnown(const char *languageCode);

typedef struct {
    /// A whisper language code ("en"), or NULL / "" for detection. English-only
    /// models always decode English; an unknown code falls back to detection.
    const char *languageCode;
    /// CPU threads; values below 1 mean one.
    int32_t threadCount;
    /// 1 or less decodes greedily; more runs beam search with that width.
    int32_t beamSize;
    /// NULL, or a token whose cancellation stops decoding early.
    const WhisperCppCancelToken *cancelToken;
} WhisperCppOptions;

WhisperCppCancelToken *WhisperCppCancelTokenCreate(void);
/// Safe from any thread, any number of times.
void WhisperCppCancelTokenCancel(WhisperCppCancelToken *token);
bool WhisperCppCancelTokenIsCancelled(const WhisperCppCancelToken *token);
void WhisperCppCancelTokenFree(WhisperCppCancelToken *token);

/// Transcribes 16 kHz mono Float32 samples. On success `*text` holds a
/// UTF-8 string (possibly empty, with whisper's leading spaces) the caller
/// releases with WhisperCppFreeText. Calls on one
/// model must be serialized; different models can run concurrently.
WhisperCppStatus WhisperCppTranscribe(WhisperCppModel *model,
    const float *samples, size_t sampleCount, WhisperCppOptions options,
    char **text);

void WhisperCppFreeText(char *text);

#ifdef __cplusplus
}
#endif
#endif
