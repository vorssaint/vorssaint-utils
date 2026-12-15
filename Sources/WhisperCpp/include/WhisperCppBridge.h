// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint
#ifndef WHISPER_CPP_BRIDGE_H
#define WHISPER_CPP_BRIDGE_H
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef struct WhisperCppModel WhisperCppModel;
typedef struct WhisperCppCancelToken WhisperCppCancelToken;

typedef enum {
    WhisperCppStatusOK = 0,
    WhisperCppStatusInvalidArgument = 1,
    WhisperCppStatusFailed = 2,
    WhisperCppStatusCancelled = 3,
    WhisperCppStatusOutOfMemory = 4,
} WhisperCppStatus;

typedef struct {
    const char *languageCode;
    int32_t threadCount;
    int32_t beamSize;
    const WhisperCppCancelToken *cancelToken;
} WhisperCppOptions;

const char *WhisperCppVersion(void);
void WhisperCppClearUnsafeEnvironment(void);
void WhisperCppSilenceLogs(void);
bool WhisperCppHasGPUBackend(void);

WhisperCppModel *WhisperCppModelLoad(const char *path, bool useGPU);
void WhisperCppModelFree(WhisperCppModel *model);

WhisperCppCancelToken *WhisperCppCancelTokenCreate(void);
void WhisperCppCancelTokenCancel(WhisperCppCancelToken *token);
void WhisperCppCancelTokenFree(WhisperCppCancelToken *token);

WhisperCppStatus WhisperCppTranscribe(WhisperCppModel *model, const float *samples,
    size_t sampleCount, WhisperCppOptions options, char **text);
void WhisperCppFreeText(char *text);

#ifdef __cplusplus
}
#endif
#endif
