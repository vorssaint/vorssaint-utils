// arch/cohere_v2/capabilities.cpp - Cohere Transcribe 2 capability defaults.
//
// load() then overrides from the GGUF (stt.capability.*, general.languages).

#include "cohere_v2.h"

namespace transcribe::cohere_v2 {

void apply_family_invariants(transcribe_model & model) {
    transcribe_capabilities & caps = model.caps;

    caps.native_sample_rate = 16000;
    caps.supports_translate = false;
    // Word times from the CTC head + word boundary head (10 ms). Segment
    // timing is the audio span of each (long-form) piece.
    caps.max_timestamp_kind = TRANSCRIBE_TIMESTAMPS_WORD;
    // Long audio is chunked (energy chunker), so there is no hard input
    // length; see model.cpp's input contract.
    caps.max_audio_ms       = 0;

    transcribe::set_feature(&model, TRANSCRIBE_FEATURE_CANCELLATION, true);
    transcribe::set_feature(&model, TRANSCRIBE_FEATURE_LONG_FORM, true);
    transcribe::set_feature(&model, TRANSCRIBE_FEATURE_TRANSCRIPT_STYLE, true);
}

}  // namespace transcribe::cohere_v2
