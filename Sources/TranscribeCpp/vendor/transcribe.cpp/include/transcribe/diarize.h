/*
 * include/transcribe/diarize.h - DIARIZE role: who spoke when.
 *
 * Includes transcribe.h; safe to include in C or C++ TUs. For models whose
 * product is speaker turns rather than text (transcribe_model_roles() has
 * TRANSCRIBE_ROLE_DIARIZE). ASR models that attribute speakers inside a
 * transcript keep using transcribe_run_params::diarize instead.
 *
 * Open a transcribe_diarize_session on a loaded model, run, then read the
 * speaker segments, or stream live audio (transcribe_diarize_stream_*).
 * Usage: docs/diarize.md. Threading and lifetime rules: docs/roles.md.
 */

#ifndef TRANSCRIBE_DIARIZE_H
#define TRANSCRIBE_DIARIZE_H

#include "transcribe.h"

#ifdef __cplusplus
extern "C" {
#endif

struct transcribe_diarize_session;

/* Static facts about a diarization model. */
struct transcribe_diarize_info {
    uint64_t struct_size;
    int32_t  sample_rate;  /* input PCM rate (16000) */
    int32_t  max_speakers; /* speaker_id is in [1, max_speakers] */
    /* false: transcribe_diarize_stream_* return NOT_IMPLEMENTED */
    bool     supports_streaming;
};

struct transcribe_diarize_session_params {
    uint64_t struct_size;
    int32_t  n_threads; /* 0 = library default */
};

struct transcribe_diarize_params {
    uint64_t                      struct_size;
    /* Typed family extension on TRANSCRIBE_EXT_SLOT_DIARIZE_RUN, or NULL. */
    const struct transcribe_ext * family;
};

/* Summary of the last run, begin, feed or flush. */
struct transcribe_diarize_result {
    uint64_t struct_size;
    /* Audio covered by final output; the clip length after run or flush.
     * During a stream a segment with t1_ms == processed_ms is still open. */
    int64_t  processed_ms;
    int32_t  n_segments; /* = transcribe_diarize_n_segments */
};

TRANSCRIBE_API void transcribe_diarize_info_init(struct transcribe_diarize_info * out);
TRANSCRIBE_API void transcribe_diarize_session_params_init(struct transcribe_diarize_session_params * params);
TRANSCRIBE_API void transcribe_diarize_params_init(struct transcribe_diarize_params * params);
TRANSCRIBE_API void transcribe_diarize_result_init(struct transcribe_diarize_result * out);

/* UNSUPPORTED_ROLE when the model does not serve TRANSCRIBE_ROLE_DIARIZE. */
TRANSCRIBE_API transcribe_status transcribe_diarize_get_info(const struct transcribe_model *  model,
                                                             struct transcribe_diarize_info * out);

/* params may be NULL for defaults. UNSUPPORTED_ROLE when the model does not
 * serve TRANSCRIBE_ROLE_DIARIZE. On failure *out_session is NULL. */
TRANSCRIBE_API transcribe_status
transcribe_diarize_session_init(struct transcribe_model *                        model,
                                const struct transcribe_diarize_session_params * params,
                                struct transcribe_diarize_session **             out_session);

/* NULL is a no-op. */
TRANSCRIBE_API void transcribe_diarize_session_free(struct transcribe_diarize_session * session);

/* Polled during a run, feed or flush; true stops it with ABORTED. */
TRANSCRIBE_API void transcribe_diarize_set_abort_callback(struct transcribe_diarize_session * session,
                                                          transcribe_abort_callback           cb,
                                                          void *                              user_data);

/*
 * Diarize one recording: 16 kHz mono float32 PCM, every sample finite.
 * params may be NULL for defaults. Replaces the previous result and ends a
 * live stream. Malformed input (NULL pointers, n_samples <= 0, NaN / Inf, a
 * bad extension) is rejected before either is touched.
 */
TRANSCRIBE_API transcribe_status transcribe_diarize_run(struct transcribe_diarize_session *      session,
                                                        const float *                            pcm,
                                                        int                                      n_samples,
                                                        const struct transcribe_diarize_params * params);

/*
 * Start a stream (required before feed); params as for run, NULL = defaults.
 * The default preset is the offline one: pass a low-latency preset for live
 * use. Ends any live stream and clears the result; invalid params change
 * nothing.
 */
TRANSCRIBE_API transcribe_status transcribe_diarize_stream_begin(struct transcribe_diarize_session *      session,
                                                                 const struct transcribe_diarize_params * params);

/*
 * Append 16 kHz mono float audio (n_samples >= 0) and run every chunk whose
 * window is complete. The segments become every turn since begin; only open
 * ones (t1_ms == processed_ms) may still change. INVALID_ARG without a live
 * stream; invalid input changes nothing; abort or an error ends the stream.
 */
TRANSCRIBE_API transcribe_status transcribe_diarize_stream_feed(struct transcribe_diarize_session * session,
                                                                const float *                       pcm,
                                                                int                                 n_samples);

/* Process the rest, close open turns and end the stream: the segments then
 * equal transcribe_diarize_run on all fed audio (under 160 samples flushes to
 * none; run rejects that). INVALID_ARG without a live stream. */
TRANSCRIBE_API transcribe_status transcribe_diarize_stream_flush(struct transcribe_diarize_session * session);

/* End the stream, drop pending audio, keep the last result. NULL or no live
 * stream: no-op. */
TRANSCRIBE_API void transcribe_diarize_stream_reset(struct transcribe_diarize_session * session);

/* Empty before any call and after one that failed past validation. */
TRANSCRIBE_API transcribe_status transcribe_diarize_get_result(const struct transcribe_diarize_session * session,
                                                               struct transcribe_diarize_result *        out);

/*
 * Speaker segments of the last run, begin, feed or flush, grouped by speaker
 * and time-ordered within a speaker; segments of different speakers may
 * overlap. 0 before any call, and 0 after one that passed input validation
 * but then failed. An out-of-range index returns OK with a zeroed row.
 */
TRANSCRIBE_API int               transcribe_diarize_n_segments(const struct transcribe_diarize_session * session);
TRANSCRIBE_API transcribe_status transcribe_diarize_get_segment(const struct transcribe_diarize_session * session,
                                                                int                                       i,
                                                                struct transcribe_speaker_segment *       out);

/* load_ms plus the stage times of the last run, begin, feed or flush. */
TRANSCRIBE_API transcribe_status transcribe_diarize_get_timings(const struct transcribe_diarize_session * session,
                                                                struct transcribe_timings *               out);

#ifdef __cplusplus
}
#endif

#endif /* TRANSCRIBE_DIARIZE_H */
