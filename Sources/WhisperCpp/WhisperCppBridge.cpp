// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint
#include "include/WhisperCppBridge.h"
#include "aneforge/whisper-aneforge.h"
#include "whisper.h"

#include <atomic>
#include <cstdlib>
#include <cstring>
#include <new>
#include <string>

struct WhisperCppModel { whisper_context *context; };
struct WhisperCppCancelToken { std::atomic<bool> cancelled{false}; };

namespace {

void discardLog(ggml_log_level, const char *, void *) {}

bool shouldAbort(void *data) {
    const auto *token = static_cast<const WhisperCppCancelToken *>(data);
    return token != nullptr && token->cancelled.load(std::memory_order_relaxed);
}

bool encoderShouldBegin(whisper_context *, whisper_state *, void *data) {
    return !shouldAbort(data);
}

bool languageIsKnown(const char *code) {
    if (code == nullptr || code[0] == '\0') return false;
    for (int id = 0; id <= whisper_lang_max_id(); id++) {
        const char *known = whisper_lang_str(id);
        if (known != nullptr && std::strcmp(known, code) == 0) return true;
    }
    return false;
}

__attribute__((constructor)) void clearUnsafeEnvironmentAtLoad() {
    WhisperCppClearUnsafeEnvironment();
}

} // namespace

extern "C" {

// Stub out upstream's experimental ANEForge dlopen loader so foreign dylibs are never loaded.
struct whisper_aneforge_context *whisper_aneforge_init(const char *) { return nullptr; }
void whisper_aneforge_encode(struct whisper_aneforge_context *, int64_t, int64_t, const float *, float *) {}
void whisper_aneforge_free(struct whisper_aneforge_context *) {}

const char *WhisperCppVersion(void) { return whisper_version(); }

void WhisperCppClearUnsafeEnvironment(void) {
    unsetenv("GGML_BACKTRACE_LLDB");
    unsetenv("GGML_BACKEND_PATH");
    unsetenv("ANEFORGE_ENCODER");
}

void WhisperCppSilenceLogs(void) { whisper_log_set(discardLog, nullptr); }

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
        whisper_context *ctx = whisper_init_from_file_with_params(path, params);
        if (ctx == nullptr) return nullptr;
        auto *model = new (std::nothrow) WhisperCppModel{ctx};
        if (model == nullptr) whisper_free(ctx);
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

WhisperCppCancelToken *WhisperCppCancelTokenCreate(void) { return new (std::nothrow) WhisperCppCancelToken(); }
void WhisperCppCancelTokenCancel(WhisperCppCancelToken *token) {
    if (token != nullptr) token->cancelled.store(true, std::memory_order_relaxed);
}
void WhisperCppCancelTokenFree(WhisperCppCancelToken *token) { delete token; }

WhisperCppStatus WhisperCppTranscribe(WhisperCppModel *model, const float *samples,
    size_t sampleCount, WhisperCppOptions options, char **text) {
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
        params.language = !whisper_is_multilingual(model->context)
            ? "en" : (languageIsKnown(options.languageCode) ? options.languageCode : nullptr);
        params.detect_language = false;

        const int result = whisper_full(model->context, params, samples, static_cast<int>(sampleCount));
        if (shouldAbort(token)) return WhisperCppStatusCancelled;
        if (result != 0) return WhisperCppStatusFailed;

        std::string joined;
        for (int i = 0, n = whisper_full_n_segments(model->context); i < n; i++) {
            if (const char *seg = whisper_full_get_segment_text(model->context, i)) joined += seg;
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

void WhisperCppFreeText(char *text) { std::free(text); }

} // extern "C"
