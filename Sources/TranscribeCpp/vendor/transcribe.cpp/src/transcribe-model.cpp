// transcribe-model.cpp - out-of-line definitions for the model and
// context base classes. Anchors the virtual destructors in one TU
// (avoids -Wweak-vtables) and holds set_languages().

#include "transcribe-model.h"

#include "transcribe-backend.h"
#include "transcribe-log.h"
#include "transcribe-session.h"

#include <cstring>
#include <utility>

transcribe_model::~transcribe_model() = default;

transcribe_status transcribe::reject_metadata_only(const transcribe_model * m, const char * entry) {
    if (m == nullptr || !m->metadata_only) {
        return TRANSCRIBE_OK;
    }
    log_msg(TRANSCRIBE_LOG_LEVEL_ERROR,
            "%s: the model was loaded with metadata_only (no weights); load it again without it to run", entry);
    return TRANSCRIBE_ERR_INVALID_ARG;
}

// Scheduler first, then the compute context (release_compute_scratch keeps
// that order). Runs after the derived destructors; see the header note.
transcribe::SessionCore::~SessionCore() {
    transcribe::release_compute_scratch(sched, compute_ctx);
}

void transcribe::SessionCore::release_scratch() noexcept {
    transcribe::release_compute_scratch(sched, compute_ctx);
    on_scratch_released();
}

transcribe_session::~transcribe_session() = default;

void transcribe_session::clear_result() {
    tokens.clear();
    words.clear();
    segments.clear();
    speaker_segments.clear();
    full_text.clear();
    raw_text.clear();
    detected_language.clear();
    result_kind = TRANSCRIBE_TIMESTAMPS_NONE;
    has_result  = false;

    // Stream snapshot — lifecycle (stream_state) is NOT touched here;
    // the streaming dispatcher manages IDLE/ACTIVE/FINISHED/FAILED
    // explicitly. Everything else is per-utterance bookkeeping that
    // belongs with the result it describes.
    stream_revision                  = 0;
    n_committed_segments             = 0;
    n_committed_words                = 0;
    n_committed_tokens               = 0;
    stream_last_status               = TRANSCRIBE_OK;
    stream_audio_input_us            = 0;
    stream_audio_committed_us        = 0;
    stream_commit_policy             = TRANSCRIBE_STREAM_COMMIT_AUTO;
    stream_stable_prefix_agreement_n = 0;
    stream_committed_text.clear();
    stream_tentative_text.clear();
    stream_raw_tentative_start_bytes = 0;
    stream_raw_history.clear();
}

void transcribe_model::set_languages(std::vector<std::string> langs) {
    // Move the strings into the model so their c_str() pointers stay valid
    // for the model's lifetime. The pointer vector is rebuilt below because
    // the previous entries dangle after the storage is replaced.
    language_storage_ = std::move(langs);

    language_ptrs_.clear();
    language_ptrs_.reserve(language_storage_.size());
    for (const auto & s : language_storage_) {
        language_ptrs_.push_back(s.c_str());
    }

    // Publish count and pointer from the same backing storage. An empty
    // vector exposes (0, nullptr) rather than (0, &empty[0]).
    caps.n_languages = static_cast<int>(language_storage_.size());
    caps.languages   = language_ptrs_.empty() ? nullptr : language_ptrs_.data();
}

void transcribe_model::set_translate_target_languages(std::vector<std::string> langs) {
    // Same discipline as set_languages(): move strings into the model,
    // rebuild the pointer vector, then publish count + pointer together.
    translate_target_storage_ = std::move(langs);

    translate_target_ptrs_.clear();
    translate_target_ptrs_.reserve(translate_target_storage_.size());
    for (const auto & s : translate_target_storage_) {
        translate_target_ptrs_.push_back(s.c_str());
    }

    caps.n_translate_target_languages = static_cast<int>(translate_target_storage_.size());
    caps.translate_target_languages   = translate_target_ptrs_.empty() ? nullptr : translate_target_ptrs_.data();
}

void transcribe_model::set_translation_pairs(std::vector<std::string> pairs) {
    translation_pair_storage_ = std::move(pairs);
}

void transcribe_model::set_language_aliases(std::vector<std::string> aliases) {
    language_alias_storage_ = std::move(aliases);
}

bool transcribe_model::accepts_language(const char * lang) const {
    if (caps.n_languages <= 0 || caps.languages == nullptr) {
        return true;
    }
    if (lang == nullptr) {
        return false;
    }
    for (int i = 0; i < caps.n_languages; ++i) {
        if (caps.languages[i] != nullptr && std::strcmp(caps.languages[i], lang) == 0) {
            return true;
        }
    }
    for (const auto & alias : language_alias_storage_) {
        if (alias == lang) {
            return true;
        }
    }
    return false;
}

bool transcribe_model::allows_translation_pair(const char * src, const char * dst) const {
    if (translation_pair_storage_.empty()) {
        return true;
    }
    if (src == nullptr || dst == nullptr || src[0] == '\0' || dst[0] == '\0') {
        return false;
    }
    const std::string pair = std::string(src) + ">" + dst;
    for (const auto & allowed : translation_pair_storage_) {
        if (allowed == pair) {
            return true;
        }
    }
    return false;
}
