// transcribe-diarize.cpp - DIARIZE role C ABI (include/transcribe/diarize.h)
// and the shared probs -> speaker segments step.

#include "transcribe-diarize.h"

#include "transcribe-abi.h"
#include "transcribe-api-guard.h"
#include "transcribe-arch.h"
#include "transcribe-model.h"

#include <cmath>
#include <cstddef>

using transcribe::api_guard_status;
using transcribe::api_guard_void;
using transcribe::check_input_struct_size;
using transcribe::check_struct_size;
using transcribe::copy_out_prefix;

namespace {

constexpr size_t k_min_info_size           = TRANSCRIBE_FIELD_END(transcribe_diarize_info, max_speakers);
constexpr size_t k_min_session_params_size = TRANSCRIBE_FIELD_END(transcribe_diarize_session_params, n_threads);
constexpr size_t k_min_params_size         = TRANSCRIBE_FIELD_END(transcribe_diarize_params, family);
constexpr size_t k_min_timings_size        = TRANSCRIBE_FIELD_END(transcribe_timings, decode_ms);
constexpr size_t k_min_result_size         = TRANSCRIBE_FIELD_END(transcribe_diarize_result, n_segments);

constexpr int64_t k_sample_rate = 16000;

const transcribe::DiarizeOps * diarize_ops(const transcribe_model * model) {
    return (model->roles & TRANSCRIBE_ROLE_DIARIZE) != 0 ? model->arch->diarize : nullptr;
}

bool supports_streaming(const transcribe::DiarizeOps * ops) {
    return ops->stream_begin != nullptr && ops->stream_feed != nullptr && ops->stream_flush != nullptr &&
           ops->stream_reset != nullptr;
}

int64_t samples_to_ms(int64_t n_samples) {
    return n_samples * 1000 / k_sample_rate;
}

// Pre-clear check of params (NULL = defaults) shared by run and begin.
transcribe_status validate_params(const transcribe_diarize_session * session,
                                  const transcribe::DiarizeOps *     ops,
                                  const transcribe_diarize_params *  params) {
    if (params == nullptr) {
        return TRANSCRIBE_OK;
    }
    if (const auto st = check_input_struct_size(params->struct_size, k_min_params_size); st != TRANSCRIBE_OK) {
        return st;
    }
    if (params->family != nullptr) {
        if (params->family->size < sizeof(struct transcribe_ext)) {
            return TRANSCRIBE_ERR_BAD_STRUCT_SIZE;
        }
        if (!transcribe_model_accepts_ext_kind(session->model, TRANSCRIBE_EXT_SLOT_DIARIZE_RUN, params->family->kind)) {
            return TRANSCRIBE_ERR_INVALID_ARG;
        }
        if (ops->run_validate != nullptr) {
            if (const auto st = ops->run_validate(params); st != TRANSCRIBE_OK) {
                return st;
            }
        }
    }
    return TRANSCRIBE_OK;
}

void clear_result(transcribe_diarize_session * s) {
    s->segments.clear();
    s->processed_ms = 0;
    s->t_mel_us     = 0;
    s->t_encode_us  = 0;
    s->t_decode_us  = 0;
}

void end_stream(transcribe_diarize_session * s, const transcribe::DiarizeOps * ops) {
    if (s->stream_live) {
        s->stream_live = false;
        ops->stream_reset(s);
    }
    s->stream_samples = 0;
    s->stream_segments.reset();
}

// A stream call that fails past validation (or throws) clears the result and
// ends the stream.
struct StreamFailureGuard {
    transcribe_diarize_session *   session;
    const transcribe::DiarizeOps * ops;
    bool                           complete = false;

    ~StreamFailureGuard() noexcept {
        if (!complete) {
            clear_result(session);
            api_guard_void("transcribe_diarize_stream_cleanup", [&] { end_stream(session, ops); });
        }
    }
};

void publish_delta(transcribe_diarize_session * s, const transcribe::DiarizeProbs & delta) {
    s->stream_segments.push(delta.probs.data(), delta.n_frames, delta.n_speakers, delta.frame_ms);
    std::vector<transcribe::SpeakerSegmentEntry> rows;
    s->stream_segments.snapshot(rows);
    s->segments.swap(rows);
    s->processed_ms = s->stream_segments.end_ms();
}

}  // namespace

void transcribe::DiarizeSegmentBuilder::reset() {
    n_speakers = 0;
    frame_ms   = 0.0;
    n_frames   = 0;
    open_start.clear();
    closed.clear();
}

void transcribe::DiarizeSegmentBuilder::push(const float * probs, int n, int n_spk, double ms) {
    if (open_start.empty()) {
        n_speakers = n_spk;
        frame_ms   = ms;
        open_start.assign(static_cast<size_t>(n_spk), -1);
        closed.assign(static_cast<size_t>(n_spk), {});
    }
    for (int t = 0; t < n; ++t) {
        const int64_t frame = n_frames + t;
        for (int s = 0; s < n_speakers; ++s) {
            const bool active = probs[static_cast<size_t>(t) * n_speakers + s] > 0.5f;
            int64_t &  start  = open_start[static_cast<size_t>(s)];
            if (active && start < 0) {
                start = frame;
            } else if (!active && start >= 0) {
                SpeakerSegmentEntry row;
                row.t0_ms      = static_cast<int64_t>(std::llround(static_cast<double>(start) * frame_ms));
                row.t1_ms      = static_cast<int64_t>(std::llround(static_cast<double>(frame) * frame_ms));
                row.speaker_id = s + 1;
                closed[static_cast<size_t>(s)].push_back(row);
                start = -1;
            }
        }
    }
    n_frames += n;
}

void transcribe::DiarizeSegmentBuilder::close() {
    for (int s = 0; s < n_speakers; ++s) {
        int64_t & start = open_start[static_cast<size_t>(s)];
        if (start >= 0) {
            SpeakerSegmentEntry row;
            row.t0_ms      = static_cast<int64_t>(std::llround(static_cast<double>(start) * frame_ms));
            row.t1_ms      = end_ms();
            row.speaker_id = s + 1;
            closed[static_cast<size_t>(s)].push_back(row);
            start = -1;
        }
    }
}

void transcribe::DiarizeSegmentBuilder::snapshot(std::vector<SpeakerSegmentEntry> & out) const {
    for (int s = 0; s < n_speakers; ++s) {
        const std::vector<SpeakerSegmentEntry> & rows = closed[static_cast<size_t>(s)];
        out.insert(out.end(), rows.begin(), rows.end());
        const int64_t start = open_start[static_cast<size_t>(s)];
        if (start >= 0) {
            SpeakerSegmentEntry row;
            row.t0_ms      = static_cast<int64_t>(std::llround(static_cast<double>(start) * frame_ms));
            row.t1_ms      = end_ms();
            row.speaker_id = s + 1;
            out.push_back(row);
        }
    }
}

int64_t transcribe::DiarizeSegmentBuilder::end_ms() const {
    return static_cast<int64_t>(std::llround(static_cast<double>(n_frames) * frame_ms));
}

void transcribe::probs_to_segments(const float *                      probs,
                                   int                                n_frames,
                                   int                                n_speakers,
                                   double                             frame_ms,
                                   std::vector<SpeakerSegmentEntry> & out) {
    DiarizeSegmentBuilder b;
    b.push(probs, n_frames, n_speakers, frame_ms);
    b.close();
    b.snapshot(out);
}

extern "C" void transcribe_diarize_info_init(struct transcribe_diarize_info * p) {
    transcribe::init_sized(p);
}

extern "C" void transcribe_diarize_session_params_init(struct transcribe_diarize_session_params * p) {
    transcribe::init_sized(p);
}

extern "C" void transcribe_diarize_params_init(struct transcribe_diarize_params * p) {
    transcribe::init_sized(p);
}

extern "C" void transcribe_diarize_result_init(struct transcribe_diarize_result * p) {
    transcribe::init_sized(p);
}

static transcribe_status diarize_get_info_impl(const transcribe_model * model, transcribe_diarize_info * out) {
    if (model == nullptr || out == nullptr) {
        return TRANSCRIBE_ERR_INVALID_ARG;
    }
    if (const auto st = check_struct_size(out->struct_size, k_min_info_size); st != TRANSCRIBE_OK) {
        return st;
    }
    const transcribe::DiarizeOps * ops = diarize_ops(model);
    if (ops == nullptr) {
        return TRANSCRIBE_ERR_UNSUPPORTED_ROLE;
    }
    transcribe_diarize_info staged{};
    staged.struct_size        = out->struct_size;
    staged.sample_rate        = 16000;
    staged.max_speakers       = ops->max_speakers(model);
    staged.supports_streaming = supports_streaming(ops);
    copy_out_prefix(out, &staged, out->struct_size, sizeof(staged));
    return TRANSCRIBE_OK;
}

static transcribe_status diarize_session_init_impl(transcribe_model *                        model,
                                                   const transcribe_diarize_session_params * params,
                                                   transcribe_diarize_session **             out) {
    if (out == nullptr) {
        return TRANSCRIBE_ERR_INVALID_ARG;
    }
    *out = nullptr;
    if (model == nullptr) {
        return TRANSCRIBE_ERR_INVALID_ARG;
    }
    const transcribe::DiarizeOps * ops = diarize_ops(model);
    if (ops == nullptr) {
        return TRANSCRIBE_ERR_UNSUPPORTED_ROLE;
    }
    if (const auto st = transcribe::reject_metadata_only(model, "transcribe_diarize_session_init");
        st != TRANSCRIBE_OK) {
        return st;
    }
    transcribe_diarize_session_params defaults;
    transcribe_diarize_session_params_init(&defaults);
    if (params == nullptr) {
        params = &defaults;
    }
    if (const auto st = check_input_struct_size(params->struct_size, k_min_session_params_size); st != TRANSCRIBE_OK) {
        return st;
    }
    if (params->n_threads < 0) {
        return TRANSCRIBE_ERR_INVALID_ARG;
    }
    *out              = ops->new_session();
    (*out)->model     = model;
    (*out)->n_threads = params->n_threads;
    return TRANSCRIBE_OK;
}

static transcribe_status diarize_run_impl(transcribe_diarize_session *      session,
                                          const float *                     pcm,
                                          int                               n_samples,
                                          const transcribe_diarize_params * params) {
    // Everything up to the commit point leaves the previous result intact.
    if (session == nullptr || pcm == nullptr || n_samples <= 0 || !transcribe::pcm_is_finite(pcm, n_samples)) {
        return TRANSCRIBE_ERR_INVALID_ARG;
    }
    const transcribe::DiarizeOps * ops = diarize_ops(session->model);
    if (const auto st = validate_params(session, ops, params); st != TRANSCRIBE_OK) {
        return st;
    }
    transcribe_diarize_params defaults;
    transcribe_diarize_params_init(&defaults);
    if (params == nullptr) {
        params = &defaults;
    }

    clear_result(session);
    end_stream(session, ops);
    transcribe::ScratchReleaseGuard release{ session, true };

    transcribe::DiarizeProbs out;
    if (const auto st = ops->run(session, pcm, n_samples, params, out); st != TRANSCRIBE_OK) {
        return st;
    }
    std::vector<transcribe::SpeakerSegmentEntry> segments;
    transcribe::probs_to_segments(out.probs.data(), out.n_frames, out.n_speakers, out.frame_ms, segments);
    session->segments.swap(segments);
    session->processed_ms = samples_to_ms(n_samples);
    return TRANSCRIBE_OK;
}

static transcribe_status diarize_stream_begin_impl(transcribe_diarize_session *      session,
                                                   const transcribe_diarize_params * params) {
    if (session == nullptr) {
        return TRANSCRIBE_ERR_INVALID_ARG;
    }
    const transcribe::DiarizeOps * ops = diarize_ops(session->model);
    if (!supports_streaming(ops)) {
        return TRANSCRIBE_ERR_NOT_IMPLEMENTED;
    }
    if (const auto st = validate_params(session, ops, params); st != TRANSCRIBE_OK) {
        return st;
    }
    transcribe_diarize_params defaults;
    transcribe_diarize_params_init(&defaults);
    if (params == nullptr) {
        params = &defaults;
    }

    StreamFailureGuard failure{ session, ops };
    clear_result(session);
    end_stream(session, ops);
    session->stream_live = true;  // so a failing begin is reset by the guard
    if (const auto st = ops->stream_begin(session, params); st != TRANSCRIBE_OK) {
        return st;
    }
    failure.complete = true;
    return TRANSCRIBE_OK;
}

static transcribe_status diarize_stream_feed_impl(transcribe_diarize_session * session,
                                                  const float *                pcm,
                                                  int                          n_samples) {
    if (session == nullptr || n_samples < 0 || (n_samples > 0 && pcm == nullptr) ||
        (n_samples > 0 && !transcribe::pcm_is_finite(pcm, n_samples))) {
        return TRANSCRIBE_ERR_INVALID_ARG;
    }
    const transcribe::DiarizeOps * ops = diarize_ops(session->model);
    if (!supports_streaming(ops)) {
        return TRANSCRIBE_ERR_NOT_IMPLEMENTED;
    }
    if (!session->stream_live) {
        return TRANSCRIBE_ERR_INVALID_ARG;
    }

    StreamFailureGuard failure{ session, ops };
    session->t_mel_us    = 0;
    session->t_encode_us = 0;
    session->t_decode_us = 0;
    transcribe::DiarizeProbs delta;
    if (const auto st = ops->stream_feed(session, pcm, n_samples, delta); st != TRANSCRIBE_OK) {
        return st;
    }
    session->stream_samples += n_samples;
    publish_delta(session, delta);
    failure.complete = true;
    return TRANSCRIBE_OK;
}

static transcribe_status diarize_stream_flush_impl(transcribe_diarize_session * session) {
    if (session == nullptr) {
        return TRANSCRIBE_ERR_INVALID_ARG;
    }
    const transcribe::DiarizeOps * ops = diarize_ops(session->model);
    if (!supports_streaming(ops)) {
        return TRANSCRIBE_ERR_NOT_IMPLEMENTED;
    }
    if (!session->stream_live) {
        return TRANSCRIBE_ERR_INVALID_ARG;
    }

    StreamFailureGuard failure{ session, ops };
    session->t_mel_us    = 0;
    session->t_encode_us = 0;
    session->t_decode_us = 0;
    transcribe::DiarizeProbs delta;
    if (const auto st = ops->stream_flush(session, delta); st != TRANSCRIBE_OK) {
        return st;
    }
    session->stream_segments.push(delta.probs.data(), delta.n_frames, delta.n_speakers, delta.frame_ms);
    session->stream_segments.close();
    std::vector<transcribe::SpeakerSegmentEntry> rows;
    session->stream_segments.snapshot(rows);
    session->segments.swap(rows);
    session->processed_ms = samples_to_ms(session->stream_samples);
    end_stream(session, ops);
    failure.complete = true;
    return TRANSCRIBE_OK;
}

extern "C" void transcribe_diarize_set_abort_callback(struct transcribe_diarize_session * session,
                                                      transcribe_abort_callback           cb,
                                                      void *                              user_data) {
    if (session != nullptr) {
        session->abort_cb       = cb;
        session->abort_userdata = user_data;
    }
}

extern "C" int transcribe_diarize_n_segments(const struct transcribe_diarize_session * session) {
    return session != nullptr ? static_cast<int>(session->segments.size()) : 0;
}

extern "C" transcribe_status transcribe_diarize_get_segment(const struct transcribe_diarize_session * session,
                                                            int                                       i,
                                                            struct transcribe_speaker_segment *       out) {
    const bool in_range = i >= 0 && i < transcribe_diarize_n_segments(session);
    return transcribe::copy_out_speaker_segment(in_range ? &session->segments[static_cast<size_t>(i)] : nullptr, out);
}

extern "C" transcribe_status transcribe_diarize_get_result(const struct transcribe_diarize_session * session,
                                                           struct transcribe_diarize_result *        out) {
    if (session == nullptr || out == nullptr) {
        return TRANSCRIBE_ERR_INVALID_ARG;
    }
    if (const auto st = check_struct_size(out->struct_size, k_min_result_size); st != TRANSCRIBE_OK) {
        return st;
    }
    transcribe_diarize_result staged{};
    staged.struct_size  = out->struct_size;
    staged.processed_ms = session->processed_ms;
    staged.n_segments   = static_cast<int32_t>(session->segments.size());
    copy_out_prefix(out, &staged, out->struct_size, sizeof(staged));
    return TRANSCRIBE_OK;
}

extern "C" transcribe_status transcribe_diarize_get_timings(const struct transcribe_diarize_session * session,
                                                            struct transcribe_timings *               out) {
    if (session == nullptr || out == nullptr) {
        return TRANSCRIBE_ERR_INVALID_ARG;
    }
    if (const auto st = check_struct_size(out->struct_size, k_min_timings_size); st != TRANSCRIBE_OK) {
        return st;
    }
    transcribe::copy_out_timings(session->model->t_load_us, session->t_mel_us, session->t_encode_us,
                                 session->t_decode_us, out);
    return TRANSCRIBE_OK;
}

// C ABI forwarders for the entry points that allocate, compute, or transfer
// ownership; the ones above are nothrow by construction.

extern "C" transcribe_status transcribe_diarize_get_info(const struct transcribe_model *  model,
                                                         struct transcribe_diarize_info * out) {
    return api_guard_status("transcribe_diarize_get_info", [&] { return diarize_get_info_impl(model, out); });
}

extern "C" transcribe_status transcribe_diarize_session_init(struct transcribe_model *                        model,
                                                             const struct transcribe_diarize_session_params * params,
                                                             struct transcribe_diarize_session **             out) {
    return api_guard_status("transcribe_diarize_session_init",
                            [&] { return diarize_session_init_impl(model, params, out); });
}

extern "C" void transcribe_diarize_session_free(struct transcribe_diarize_session * session) {
    api_guard_void("transcribe_diarize_session_free", [&] { delete session; });
}

extern "C" transcribe_status transcribe_diarize_run(struct transcribe_diarize_session *      session,
                                                    const float *                            pcm,
                                                    int                                      n_samples,
                                                    const struct transcribe_diarize_params * params) {
    return api_guard_status("transcribe_diarize_run",
                            [&] { return diarize_run_impl(session, pcm, n_samples, params); });
}

extern "C" transcribe_status transcribe_diarize_stream_begin(struct transcribe_diarize_session *      session,
                                                             const struct transcribe_diarize_params * params) {
    return api_guard_status("transcribe_diarize_stream_begin",
                            [&] { return diarize_stream_begin_impl(session, params); });
}

extern "C" transcribe_status transcribe_diarize_stream_feed(struct transcribe_diarize_session * session,
                                                            const float *                       pcm,
                                                            int                                 n_samples) {
    return api_guard_status("transcribe_diarize_stream_feed",
                            [&] { return diarize_stream_feed_impl(session, pcm, n_samples); });
}

extern "C" transcribe_status transcribe_diarize_stream_flush(struct transcribe_diarize_session * session) {
    return api_guard_status("transcribe_diarize_stream_flush", [&] { return diarize_stream_flush_impl(session); });
}

extern "C" void transcribe_diarize_stream_reset(struct transcribe_diarize_session * session) {
    api_guard_void("transcribe_diarize_stream_reset", [&] {
        if (session != nullptr && session->stream_live) {
            end_stream(session, diarize_ops(session->model));
        }
    });
}
