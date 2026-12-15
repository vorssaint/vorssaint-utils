// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint
#include "include/WhisperCppBridge.h"
#include "whisper.h"

#include <atomic>
#include <cstdlib>
#include <cstring>
#include <new>
#include <string>

struct WhisperCppModel {
    whisper_context *context;
};

struct WhisperCppCancelToken {
    std::atomic<bool> cancelled{false};
};

namespace {

void discardLog(ggml_log_level, const char *, void *) {}

bool shouldAbort(void *data) {
    const auto *token = static_cast<const WhisperCppCancelToken *>(data);
    return token != nullptr && token->cancelled.load(std::memory_order_relaxed);
}

bool encoderShouldBegin(whisper_context *, whisper_state *, void *data) {
    return !shouldAbort(data);
}

// Runs when the app is loaded, before main and any other thread, so no
// ggml or whisper.cpp code can read these first.
__attribute__((constructor)) void clearUnsafeEnvironmentAtLoad() {
    WhisperCppClearUnsafeEnvironment();
}

} // namespace

extern "C" {

const char *WhisperCppVersion(void) {
    return whisper_version();
}

const char *WhisperCppSystemInfo(void) {
    return whisper_print_system_info();
}

void WhisperCppClearUnsafeEnvironment(void) {
    // ggml runs gdb or lldb from PATH on an abort when this is set.
    unsetenv("GGML_BACKTRACE_LLDB");
    // ggml loads a backend library from this path when it loads backends.
    unsetenv("GGML_BACKEND_PATH");
    // whisper.cpp loads an ANEForge encoder from this folder (stubbed out
    // here, cleared all the same).
    unsetenv("ANEFORGE_ENCODER");
}

void WhisperCppSilenceLogs(void) {
    whisper_log_set(discardLog, nullptr);
}

bool WhisperCppHasGPUBackend(void) {
#ifdef GGML_USE_METAL
    return true;
#else
    return false;
#endif
}

WhisperCppModel *WhisperCppModelLoad(const char *path, bool useGPU) {
    if (path == nullptr || path[0] == '\0') return nullptr;
    try {
        whisper_context_params params = whisper_context_default_params();
        params.use_gpu = useGPU;
        params.flash_attn = true;
        whisper_context *context = whisper_init_from_file_with_params(path, params);
        if (context == nullptr) return nullptr;
        auto *model = new (std::nothrow) WhisperCppModel{context};
        if (model == nullptr) whisper_free(context);
        return model;
    } catch (...) {
        return nullptr;
    }
}

void WhisperCppModelFree(WhisperCppModel *model) {
    if (model == nullptr) return;
    whisper_free(model->context);
    delete model;
}

bool WhisperCppModelIsMultilingual(const WhisperCppModel *model) {
    return model != nullptr && whisper_is_multilingual(model->context) != 0;
}

bool WhisperCppLanguageIsKnown(const char *languageCode) {
    if (languageCode == nullptr || languageCode[0] == '\0') return false;
    // whisper_lang_id logs an error for unknown codes; look the code up in
    // the table directly instead.
    for (int id = 0; id <= whisper_lang_max_id(); id++) {
        const char *known = whisper_lang_str(id);
        if (known != nullptr && std::strcmp(known, languageCode) == 0) return true;
    }
    return false;
}

WhisperCppCancelToken *WhisperCppCancelTokenCreate(void) {
    return new (std::nothrow) WhisperCppCancelToken();
}

void WhisperCppCancelTokenCancel(WhisperCppCancelToken *token) {
    if (token != nullptr) token->cancelled.store(true, std::memory_order_relaxed);
}

bool WhisperCppCancelTokenIsCancelled(const WhisperCppCancelToken *token) {
    return shouldAbort(const_cast<WhisperCppCancelToken *>(token));
}

void WhisperCppCancelTokenFree(WhisperCppCancelToken *token) {
    delete token;
}

WhisperCppStatus WhisperCppTranscribe(WhisperCppModel *model,
    const float *samples, size_t sampleCount, WhisperCppOptions options,
    char **text) {
    if (text == nullptr) return WhisperCppStatusInvalidArgument;
    *text = nullptr;
    if (model == nullptr || samples == nullptr || sampleCount == 0
        || sampleCount > static_cast<size_t>(INT32_MAX)) {
        return WhisperCppStatusInvalidArgument;
    }
    void *token = const_cast<WhisperCppCancelToken *>(options.cancelToken);
    if (shouldAbort(token)) return WhisperCppStatusCancelled;

    try {
        const bool beam = options.beamSize > 1;
        whisper_full_params params = whisper_full_default_params(
            beam ? WHISPER_SAMPLING_BEAM_SEARCH : WHISPER_SAMPLING_GREEDY);
        if (beam) params.beam_search.beam_size = options.beamSize;
        params.n_threads = options.threadCount > 0 ? options.threadCount : 1;
        params.translate = false;
        params.no_context = true;
        params.no_timestamps = true;
        params.single_segment = false;
        params.print_special = false;
        params.print_progress = false;
        params.print_realtime = false;
        params.print_timestamps = false;
        params.suppress_blank = true;
        params.suppress_nst = true;
        params.initial_prompt = nullptr;
        params.abort_callback = shouldAbort;
        params.abort_callback_user_data = token;
        params.encoder_begin_callback = encoderShouldBegin;
        params.encoder_begin_callback_user_data = token;

        // English-only models know no other language and misbehave when
        // asked to detect one, so they always decode English.
        const char *language = nullptr;
        if (!whisper_is_multilingual(model->context)) {
            language = "en";
        } else if (WhisperCppLanguageIsKnown(options.languageCode)) {
            language = options.languageCode;
        }
        params.language = language;
        params.detect_language = false;

        const int result = whisper_full(model->context, params, samples,
                                        static_cast<int>(sampleCount));
        if (shouldAbort(token)) return WhisperCppStatusCancelled;
        if (result != 0) return WhisperCppStatusFailed;

        std::string joined;
        const int segments = whisper_full_n_segments(model->context);
        for (int index = 0; index < segments; index++) {
            const char *segment = whisper_full_get_segment_text(model->context, index);
            if (segment != nullptr) joined += segment;
        }
        char *copy = static_cast<char *>(std::malloc(joined.size() + 1));
        if (copy == nullptr) return WhisperCppStatusOutOfMemory;
        std::memcpy(copy, joined.c_str(), joined.size() + 1);
        *text = copy;
        return WhisperCppStatusOK;
    } catch (const std::bad_alloc &) {
        return WhisperCppStatusOutOfMemory;
    } catch (...) {
        return WhisperCppStatusFailed;
    }
}

void WhisperCppFreeText(char *text) {
    std::free(text);
}

} // extern "C"
