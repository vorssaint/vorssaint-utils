// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint
#include "include/TranscribeCppBridge.h"
#include "transcribe.h"

#include <atomic>
#include <cstdlib>
#include <cstring>
#include <new>
#include <string>
#include <strings.h>

struct TranscribeCppCancelToken { std::atomic<bool> cancelled{false}; };

struct TranscribeCppModel {
    std::string path;
    int32_t threadCount = 0;
    transcribe_model *model = nullptr;
    transcribe_session *session = nullptr;
    bool onGPU = false;
    /// Open streams hold sessions on `model`, so it can't be reloaded under them.
    int streams = 0;

    void release() {
        transcribe_session_free(session);
        session = nullptr;
        transcribe_model_free(model);
        model = nullptr;
    }
};

namespace {

bool shouldAbort(void *data) {
    const auto *token = static_cast<const TranscribeCppCancelToken *>(data);
    return token != nullptr && token->cancelled.load(std::memory_order_relaxed);
}

/// Recreates the session on the already-loaded model so a failed run never poisons the next one.
void resetSession(TranscribeCppModel &m) {
    if (m.model == nullptr) return;
    transcribe_session_free(m.session);
    m.session = nullptr;
    transcribe_session_params session;
    transcribe_session_params_init(&session);
    session.n_threads = m.threadCount > 0 ? m.threadCount : 0;
    if (transcribe_session_init(m.model, &session, &m.session) != TRANSCRIBE_OK) {
        m.session = nullptr;
    }
}

/// Loads the model and opens its session on the requested backend; false leaves nothing loaded.
bool open(TranscribeCppModel &m, transcribe_backend_request backend) {
    transcribe_model_load_params load;
    transcribe_model_load_params_init(&load);
    load.backend = backend;
    if (transcribe_model_load_file(m.path.c_str(), &load, &m.model) != TRANSCRIBE_OK || m.model == nullptr) {
        m.model = nullptr;
        return false;
    }
    transcribe_session_params session;
    transcribe_session_params_init(&session);
    session.n_threads = m.threadCount > 0 ? m.threadCount : 0;
    if (transcribe_session_init(m.model, &session, &m.session) != TRANSCRIBE_OK || m.session == nullptr) {
        m.session = nullptr;
        m.release();
        return false;
    }
    m.onGPU = strcasecmp(transcribe_model_backend(m.model), "cpu") != 0;
    return true;
}

char *copy(const char *text) {
    if (text == nullptr) return nullptr;
    const size_t length = std::strlen(text);
    auto *out = static_cast<char *>(std::malloc(length + 1));
    if (out != nullptr) std::memcpy(out, text, length + 1);
    return out;
}

TranscribeCppStatus bridgeStatus(transcribe_status status) {
    switch (status) {
    case TRANSCRIBE_OK: return TranscribeCppStatusOK;
    case TRANSCRIBE_ERR_ABORTED: return TranscribeCppStatusCancelled;
    case TRANSCRIBE_ERR_OOM: return TranscribeCppStatusOutOfMemory;
    case TRANSCRIBE_ERR_INPUT_TOO_LONG: return TranscribeCppStatusInputTooLong;
    case TRANSCRIBE_ERR_OUTPUT_TRUNCATED:
    case TRANSCRIBE_ERR_OUTPUT_REPETITION: return TranscribeCppStatusOutputTruncated;
    case TRANSCRIBE_ERR_UNSUPPORTED_LANGUAGE: return TranscribeCppStatusUnsupportedLanguage;
    case TRANSCRIBE_ERR_INVALID_ARG:
    case TRANSCRIBE_ERR_BAD_STRUCT_SIZE: return TranscribeCppStatusInvalidArgument;
    default: return TranscribeCppStatusFailed;
    }
}

__attribute__((constructor)) void clearUnsafeEnvironmentAtLoad() {
    TranscribeCppClearUnsafeEnvironment();
}

} // namespace

extern "C" {

const char *TranscribeCppVersion(void) { return transcribe_version(); }

void TranscribeCppClearUnsafeEnvironment(void) {
    // Variables through which the unmodified sources would run or load outside code, or read
    // and write files the app didn't choose. See vendor/VENDORED.md.
    for (const char *name : {"GGML_BACKTRACE_LLDB", "GGML_BACKEND_PATH", "TRANSCRIBE_DUMP_DIR",
                             "TRANSCRIBE_MEL_FROM_REF", "TRANSCRIBE_NEMOTRON3_DIAR_COMPRESS_FROM_REF",
                             "TRANSCRIBE_TEST_DEV_INIT_THROW", "TRANSCRIBE_TEST_TEARDOWN_THROW",
                             "TRANSCRIBE_TEST_METAL_NO_SIMDGROUP_MM"}) {
        unsetenv(name);
    }
}

void TranscribeCppSilenceLogs(void) { transcribe_log_set(nullptr, nullptr); }

bool TranscribeCppHasGPUBackend(void) { return transcribe_backend_available(TRANSCRIBE_BACKEND_METAL); }

TranscribeCppModel *TranscribeCppModelLoad(const char *path, bool useGPU, int32_t threadCount) {
    if (path == nullptr || path[0] == '\0') return nullptr;
    try {
        auto *m = new (std::nothrow) TranscribeCppModel();
        if (m == nullptr) return nullptr;
        m->path = path;
        m->threadCount = threadCount;
        if ((useGPU && open(*m, TRANSCRIBE_BACKEND_AUTO)) || open(*m, TRANSCRIBE_BACKEND_CPU)) return m;
        delete m;
        return nullptr;
    } catch (...) {
        return nullptr;
    }
}

void TranscribeCppModelFree(TranscribeCppModel *model) {
    if (model == nullptr) return;
    model->release();
    delete model;
}

TranscribeCppModelInfo TranscribeCppModelGetInfo(const TranscribeCppModel *model) {
    TranscribeCppModelInfo info{};
    if (model == nullptr || model->model == nullptr) return info;
    transcribe_capabilities caps;
    transcribe_capabilities_init(&caps);
    if (transcribe_model_get_capabilities(model->model, &caps) != TRANSCRIBE_OK) return info;
    info.supportsLanguageDetection = caps.supports_language_detect;
    info.supportsStreaming = caps.supports_streaming;
    info.maxAudioMilliseconds = caps.max_audio_ms > 0 ? caps.max_audio_ms : 0;
    info.languageCount = caps.n_languages > 0 && caps.languages != nullptr ? caps.n_languages : 0;
    info.supportsLongForm = transcribe_model_supports(model->model, TRANSCRIBE_FEATURE_LONG_FORM);
    info.supportsVocabulary = transcribe_model_supports(model->model, TRANSCRIBE_FEATURE_VOCABULARY);
    return info;
}

const char *TranscribeCppModelLanguage(const TranscribeCppModel *model, int32_t index) {
    if (model == nullptr || model->model == nullptr || index < 0) return nullptr;
    transcribe_capabilities caps;
    transcribe_capabilities_init(&caps);
    if (transcribe_model_get_capabilities(model->model, &caps) != TRANSCRIBE_OK
        || caps.languages == nullptr || index >= caps.n_languages) {
        return nullptr;
    }
    return caps.languages[index];
}

const char *TranscribeCppModelBackend(const TranscribeCppModel *model) {
    return model == nullptr || model->model == nullptr ? "" : transcribe_model_backend(model->model);
}

TranscribeCppCancelToken *TranscribeCppCancelTokenCreate(void) { return new (std::nothrow) TranscribeCppCancelToken(); }
void TranscribeCppCancelTokenCancel(TranscribeCppCancelToken *token) {
    if (token != nullptr) token->cancelled.store(true, std::memory_order_relaxed);
}
void TranscribeCppCancelTokenFree(TranscribeCppCancelToken *token) { delete token; }

TranscribeCppStatus TranscribeCppTranscribe(TranscribeCppModel *model, const float *samples,
    size_t sampleCount, TranscribeCppOptions options, char **text, char **detectedLanguage) {
    if (text == nullptr || detectedLanguage == nullptr) return TranscribeCppStatusInvalidArgument;
    *text = nullptr;
    *detectedLanguage = nullptr;
    if (model == nullptr || model->session == nullptr || samples == nullptr || sampleCount == 0
        || sampleCount > static_cast<size_t>(INT32_MAX) || options.vocabularyCount < 0
        || (options.vocabularyCount > 0 && options.vocabulary == nullptr)) {
        return TranscribeCppStatusInvalidArgument;
    }
    void *token = const_cast<TranscribeCppCancelToken *>(options.cancelToken);
    if (shouldAbort(token)) return TranscribeCppStatusCancelled;

    try {
        transcribe_run_params params;
        transcribe_run_params_init(&params);
        params.task = TRANSCRIBE_TASK_TRANSCRIBE;
        params.timestamps = TRANSCRIBE_TIMESTAMPS_NONE;
        params.language = options.language != nullptr && options.language[0] != '\0' ? options.language : nullptr;
        if (options.vocabularyCount > 0 && transcribe_model_supports(model->model, TRANSCRIBE_FEATURE_VOCABULARY)) {
            params.vocabulary = options.vocabulary;
            params.n_vocabulary = options.vocabularyCount;
        }

        transcribe_status status = TRANSCRIBE_ERR_BACKEND;
        for (int attempt = 0; attempt < 2; attempt++) {
            transcribe_set_abort_callback(model->session, shouldAbort, token);
            status = transcribe_run(model->session, samples, static_cast<int>(sampleCount), &params);
            // A custom dictionary term containing a control-token literal triggers INVALID_ARG;
            // drop vocabulary and retry once so user vocabulary never breaks dictation.
            if (status == TRANSCRIBE_ERR_INVALID_ARG && params.n_vocabulary > 0 && !shouldAbort(token)) {
                params.vocabulary = nullptr;
                params.n_vocabulary = 0;
                status = transcribe_run(model->session, samples, static_cast<int>(sampleCount), &params);
            }
            transcribe_set_abort_callback(model->session, nullptr, nullptr);
            // A GPU failure is recoverable: reload on the CPU and run again, once.
            if (status != TRANSCRIBE_ERR_BACKEND || !model->onGPU || model->streams > 0 || shouldAbort(token)) break;
            model->release();
            if (!open(*model, TRANSCRIBE_BACKEND_CPU)) return TranscribeCppStatusFailed;
        }
        if (shouldAbort(token) || status == TRANSCRIBE_ERR_ABORTED) {
            resetSession(*model);
            return TranscribeCppStatusCancelled;
        }
        const TranscribeCppStatus result = bridgeStatus(status);
        if (result != TranscribeCppStatusOK && result != TranscribeCppStatusOutputTruncated) {
            resetSession(*model);
            return result;
        }

        *text = copy(transcribe_full_text(model->session));
        if (*text == nullptr) {
            if (result != TranscribeCppStatusOK) resetSession(*model);
            return TranscribeCppStatusOutOfMemory;
        }
        const char *language = transcribe_detected_language(model->session);
        if (language != nullptr && language[0] != '\0') *detectedLanguage = copy(language);
        if (result != TranscribeCppStatusOK) resetSession(*model);
        return result;
    } catch (const std::bad_alloc &) {
        return TranscribeCppStatusOutOfMemory;
    } catch (...) {
        return TranscribeCppStatusFailed;
    }
}

void TranscribeCppFreeText(char *text) { std::free(text); }

struct TranscribeCppStream {
    TranscribeCppModel *owner = nullptr;
    transcribe_session *session = nullptr;
};

TranscribeCppStream *TranscribeCppStreamBegin(TranscribeCppModel *model, const char *language,
    const TranscribeCppCancelToken *cancelToken) {
    if (model == nullptr || model->model == nullptr) return nullptr;
    try {
        transcribe_capabilities caps;
        transcribe_capabilities_init(&caps);
        if (transcribe_model_get_capabilities(model->model, &caps) != TRANSCRIBE_OK || !caps.supports_streaming) {
            return nullptr;
        }
        transcribe_session_params sessionParams;
        transcribe_session_params_init(&sessionParams);
        sessionParams.n_threads = model->threadCount > 0 ? model->threadCount : 0;
        transcribe_session *session = nullptr;
        if (transcribe_session_init(model->model, &sessionParams, &session) != TRANSCRIBE_OK || session == nullptr) {
            return nullptr;
        }
        transcribe_set_abort_callback(session, shouldAbort, const_cast<TranscribeCppCancelToken *>(cancelToken));

        transcribe_run_params params;
        transcribe_run_params_init(&params);
        params.task = TRANSCRIBE_TASK_TRANSCRIBE;
        params.timestamps = TRANSCRIBE_TIMESTAMPS_NONE;
        params.language = language != nullptr && language[0] != '\0' ? language : nullptr;
        transcribe_stream_params streamParams;
        transcribe_stream_params_init(&streamParams);
        transcribe_status status = transcribe_stream_begin(session, &params, &streamParams);
        if (status == TRANSCRIBE_ERR_UNSUPPORTED_LANGUAGE && params.language != nullptr) {
            params.language = nullptr;
            status = transcribe_stream_begin(session, &params, &streamParams);
        }
        auto *stream = status == TRANSCRIBE_OK ? new (std::nothrow) TranscribeCppStream() : nullptr;
        if (stream == nullptr) {
            transcribe_session_free(session);
            return nullptr;
        }
        stream->owner = model;
        stream->session = session;
        model->streams++;
        return stream;
    } catch (...) {
        return nullptr;
    }
}

TranscribeCppStatus TranscribeCppStreamFeed(TranscribeCppStream *stream, const float *samples,
    size_t sampleCount, char **text) {
    if (text == nullptr) return TranscribeCppStatusInvalidArgument;
    *text = nullptr;
    if (stream == nullptr || stream->session == nullptr || samples == nullptr || sampleCount == 0
        || sampleCount > static_cast<size_t>(INT32_MAX)) {
        return TranscribeCppStatusInvalidArgument;
    }
    try {
        transcribe_stream_update update;
        transcribe_stream_update_init(&update);
        const transcribe_status status = transcribe_stream_feed(stream->session, samples,
                                                                static_cast<int>(sampleCount), &update);
        if (status != TRANSCRIBE_OK) return bridgeStatus(status);
        if (!update.committed_changed && !update.tentative_changed && !update.result_changed) {
            return TranscribeCppStatusOK;
        }
        transcribe_stream_text snapshot;
        transcribe_stream_text_init(&snapshot);
        if (transcribe_stream_get_text(stream->session, &snapshot) != TRANSCRIBE_OK) return TranscribeCppStatusOK;
        // Committed bytes never flicker; the tentative tail may change on every feed.
        std::string visible;
        if (snapshot.committed_text != nullptr) visible.append(snapshot.committed_text, snapshot.committed_text_bytes);
        if (snapshot.tentative_text != nullptr) visible.append(snapshot.tentative_text, snapshot.tentative_text_bytes);
        if (visible.empty() && snapshot.full_text != nullptr) visible.append(snapshot.full_text, snapshot.full_text_bytes);
        *text = copy(visible.c_str());
        return *text == nullptr ? TranscribeCppStatusOutOfMemory : TranscribeCppStatusOK;
    } catch (const std::bad_alloc &) {
        return TranscribeCppStatusOutOfMemory;
    } catch (...) {
        return TranscribeCppStatusFailed;
    }
}

void TranscribeCppStreamFree(TranscribeCppStream *stream) {
    if (stream == nullptr) return;
    transcribe_session_free(stream->session);
    if (stream->owner != nullptr && stream->owner->streams > 0) stream->owner->streams--;
    delete stream;
}

} // extern "C"
