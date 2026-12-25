// arch/sortformer/sortformer.h - Sortformer-family internal model and
// context types. Sortformer is an `encoder-diarizer`: a NEST/FastConformer
// encoder (the same NeMo ConformerEncoder Parakeet ports, reused verbatim
// via parakeet::build_encoder_graph) followed by a Linear projection, an
// 18-layer post-LN Transformer encoder, and a 4-way sigmoid speaker head.
// No tokenizer, no decoder, no text: the product is a T x 4 per-frame
// speaker-activity probability matrix.
//
// The central dispatcher talks to the family only through the Arch trait
// and the base classes.

#pragma once

#include "../parakeet/encoder.h"  // build_encoder_graph
#include "../parakeet/weights.h"  // ParakeetHParams / ParakeetWeights (conformer)
#include "transcribe-backend.h"
#include "transcribe-diarize.h"
#include "transcribe-load-common.h"
#include "transcribe-mel.h"
#include "transcribe-model.h"
#include "transcribe/sortformer.h"  // public preset enum + diarize ext
#include "weights.h"

#include <cstdint>
#include <optional>
#include <string>
#include <vector>

struct ggml_context;
struct ggml_tensor;
struct ggml_backend;
struct ggml_backend_buffer;
struct ggml_backend_sched;
struct gguf_context;
typedef struct ggml_backend *        ggml_backend_t;
typedef struct ggml_backend_buffer * ggml_backend_buffer_t;
typedef struct ggml_backend_sched *  ggml_backend_sched_t;

namespace transcribe::sortformer {

// Concrete model. Owns ctx_meta (every weight tensor's data buffer);
// the destructor frees it, invalidating every borrowed ggml_tensor* in
// `conformer` / `weights`.
struct SortformerModel final : public transcribe_model {
    SortformerHParams hparams;

    // Conformer encoder reuse. `conformer_hp` carries only the encoder +
    // frontend fields parakeet::build_encoder_graph reads; `conformer`
    // holds only pre_encode + blocks (predictor/joint/etc. stay empty).
    transcribe::parakeet::ParakeetHParams conformer_hp;
    transcribe::parakeet::ParakeetWeights conformer;

    // Sortformer-specific weights (encoder_proj + transformer + diar head).
    SortformerWeights weights;

    ggml_context *                         ctx_meta = nullptr;
    transcribe::BackendPlan                plan;
    transcribe::load_common::WeightStorage weight_storage;

    // Fused conformer BN params (computed at load from the raw BN tensors).
    ggml_context *        bn_fused_ctx    = nullptr;
    ggml_backend_buffer_t bn_fused_buffer = nullptr;

    // Mel front-end, constructed once at load() from hparams.
    std::optional<transcribe::MelFrontend> mel;

    SortformerModel() = default;
    ~SortformerModel() override;

    // No tokenizer for a diarizer.
    const transcribe::Tokenizer * tokenizer() const override { return nullptr; }
};

// Streaming operating point (resolved from GGUF stream defaults; a later
// change will expose the presets via a stream extension). All lengths are
// in 80 ms diar frames.
struct SortformerStreamParams {
    int   chunk_len                   = 188;
    int   chunk_left_context          = 1;
    int   chunk_right_context         = 1;
    int   fifo_len                    = 0;
    int   spkcache_len                = 188;
    int   spkcache_update_period      = 188;
    int   spkcache_sil_frames_per_spk = 3;
    float sil_threshold               = 0.2f;
    float pred_score_threshold        = 0.25f;
    float scores_boost_latest         = 0.05f;
    float strong_boost_rate           = 0.75f;
    float weak_boost_rate             = 1.5f;
    float min_pos_scores_rate         = 0.5f;
    int   max_index                   = 99999;

    // External-cadence chunking (multitalker bundle only; 0 = off, the
    // standalone uniform-window path). When feat_first_chunk > 0 the core
    // mirrors NeMo's CacheAwareStreamingAudioBuffer windows instead of the
    // uniform streaming_feat_loader ones: the first chunk consumes
    // feat_first_chunk mel frames, each later chunk consumes
    // chunk_len*sub new frames with feat_cache frames of real left
    // context prepended, and drop_pre_encode pre-encode output frames are
    // discarded per later chunk (the duplicated / partially-contexted
    // outputs). chunk_left/right_context must be 0 in this mode.
    int feat_first_chunk = 0;
    int feat_cache       = 0;
    int drop_pre_encode  = 0;
};

// Host-side streaming state (AOSC speaker cache + FIFO), mirroring NeMo's
// StreamingSortformerState. Embeddings are 512-dim pre_encode outputs stored
// row-major [n_frames, enc_d_model]; preds are [n_frames, n_spk].
struct SortformerStreamState {
    std::vector<float> spkcache;                     // [spkcache_n * D]
    std::vector<float> spkcache_preds;               // [spkcache_n * S]
    int                spkcache_n          = 0;
    bool               spkcache_preds_init = false;  // NeMo: spkcache_preds is None until first compress
    std::vector<float> fifo;                         // [fifo_n * D]
    std::vector<float> fifo_preds;                   // [fifo_n * S]
    int                fifo_n = 0;
    std::vector<float> mean_sil_emb;                 // [D]
    int64_t            n_sil_frames = 0;
    std::vector<float> total_preds;                  // [T_total * S], accumulated chunk preds
    int                total_n        = 0;
    int                compress_count = 0;           // # _compress_spkcache calls (parity-dump index)

    void reset(int emb_dim) {
        spkcache.clear();
        spkcache_preds.clear();
        spkcache_n          = 0;
        spkcache_preds_init = false;
        fifo.clear();
        fifo_preds.clear();
        fifo_n = 0;
        mean_sil_emb.assign(static_cast<size_t>(emb_dim), 0.0f);
        n_sil_frames = 0;
        total_preds.clear();
        total_n        = 0;
        compress_count = 0;
    }
};

// Resolve the streaming operating point, lowest to highest precedence:
// GGUF-shipped stream cfg < public run-ext preset (transcribe_sortformer_
// stream_ext; DEFAULT keeps the GGUF cfg) < TRANSCRIBE_SORTFORMER_STREAM_
// PRESET env (very_high_latency / high_latency / low_latency / small;
// validation hook) < per-field env overrides. Defined in stream.cpp.
SortformerStreamParams resolve_stream_params(const SortformerHParams & hp, transcribe_sortformer_preset preset);

// Exact host ports of the NeMo sync-streaming primitives (batch=1). All
// embeddings row-major [n_frames, emb_dim]; preds row-major [n_frames, n_spk].
// Defined in stream.cpp.
void streaming_update_sync(SortformerStreamState &        st,
                           const SortformerStreamParams & p,
                           int                            n_spk,
                           int                            emb_dim,
                           const std::vector<float> &     chunk_embs,
                           int                            T_diar,
                           const std::vector<float> &     preds,
                           int                            T_concat,
                           int                            lc,
                           int                            rc);

// Compress st.spkcache (spkcache_n > spkcache_len frames) in place down to
// spkcache_len frames, matching sortformer_modules._compress_spkcache.
void compress_spkcache(SortformerStreamState & st, const SortformerStreamParams & p, int n_spk, int emb_dim);

// Scratch for one streaming diarization forward, owned by whichever session
// drives it: the sortformer session (standalone family) or the parakeet
// session (multitalker bundle). compute_ctx is (re)created per chunk by
// diar_stream_advance and freed by the destructor.
struct DiarStreamScratch {
    ggml_context *     compute_ctx = nullptr;
    std::vector<float> pos_buf;
    std::vector<float> pos_div_term;

    // Streaming scratch (AOSC/FIFO path).
    SortformerStreamState stream;
    int                   chunk_stt = 0;      // mel frame where the next chunk starts
    int                   chunk_idx = 0;      // chunks run since diar_stream_start
    std::vector<float>    chunk_mel_buf;      // [n_mels * M] mel window for Graph A
    std::vector<float>    chunk_embs_host;    // [T_diar * enc_d_model] pre_encode readback
    std::vector<float>    concat_host;        // [T_concat * enc_d_model] Graph B input
    std::vector<float>    stream_preds_host;  // [T_concat * n_spk] Graph B readback

    DiarStreamScratch() = default;
    ~DiarStreamScratch();
};

// One DIARIZE stream: the PCM from the next mel segment's start and the mel
// (time-major) from the oldest frame the next chunk window reads.
struct SortformerPushStream {
    SortformerStreamParams P;
    std::vector<float>     pcm_tail;  // PCM from sample pcm_tail_base on
    int64_t                pcm_tail_base = 0;
    int64_t                pcm_received  = 0;
    std::vector<float>     mel_tm;          // [mel_frames - mel_base, n_mels], time-major
    int64_t                mel_base   = 0;  // absolute index of mel_tm's first frame
    int64_t                mel_frames = 0;  // final mel frames so far (absolute)
    std::vector<float>     seg_mel;         // scratch: one segment's mel
    std::vector<float>     dump_probs;      // only when tensor dumping is on

    void clear() { *this = SortformerPushStream{}; }
};

// Concrete DIARIZE session. The per-call compute context and multi-backend
// scheduler are owned by the SessionCore base (sched / compute_ctx).
struct SortformerSession final : public transcribe_diarize_session {
    // Per-session scratch reused across runs.
    std::vector<float> mel_buf;
    std::vector<float> probs_host;  // [n_spk * T], read back from diar.preds

    // Streaming scratch (AOSC/FIFO path + rel-pos tables, shared with the
    // offline forward's pos_emb fill).
    DiarStreamScratch scratch;

    SortformerPushStream push;
};

// ---- Embedded-diarizer surface (multitalker bundle) -------------------- //
//
// A multitalker Parakeet bundle GGUF carries this diarizer's tensors under
// a name prefix (stt.parakeet.diarizer.tensor_prefix, "sortformer.") next
// to the ASR's own tensors, and its hparams under the usual
// stt.sortformer.* KVs. The host family owns the storage (its ctx_meta /
// backend buffers); this surface only resolves borrowed tensor pointers
// and runs the forward on the host's scheduler.

// Weight + hparam core of a diarizer embedded in another family's GGUF.
struct SortformerEmbedded {
    SortformerHParams                     hp;
    transcribe::parakeet::ParakeetHParams conformer_hp;
    transcribe::parakeet::ParakeetWeights conformer;  // pre_encode + blocks only
    SortformerWeights                     weights;
};

// Read stt.sortformer.* hparams from `gguf` and resolve every diarizer
// tensor (conformer + sortformer-specific) in `ctx_meta` under
// `tensor_prefix`. Defined in model.cpp.
transcribe_status init_embedded_diarizer(const gguf_context * gguf,
                                         ggml_context *       ctx_meta,
                                         const char *         tensor_prefix,
                                         SortformerEmbedded & out);

// Fuse the embedded conformer's BatchNorm into scale/bias tensors allocated
// on `backend` (must run AFTER tensor data is uploaded). The caller owns and
// frees *out_ctx / *out_buffer. Defined in model.cpp.
transcribe_status fuse_embedded_diar_bn(SortformerEmbedded &    e,
                                        ggml_backend_t          backend,
                                        ggml_context **         out_ctx,
                                        ggml_backend_buffer_t * out_buffer);

// Absolute mel frames [base, n_frames): row-major [n_mels, n_frames] (whole
// clip) or time-major [n_frames - base, n_mels] (stream).
struct DiarMelView {
    const float * data       = nullptr;
    int           n_mels     = 0;
    int64_t       base       = 0;
    int64_t       n_frames   = 0;
    bool          time_major = false;
};

// Incremental AOSC/FIFO driver: advance runs every chunk whose window is
// available (feat_len < 0: full windows only; else the rest with end-of-audio
// truncation), appending to sc.stream.total_preds. Advancing piecewise equals
// one whole-mel pass. Open streams need P.feat_first_chunk == 0.
void              diar_stream_start(DiarStreamScratch & sc, int emb_dim);
transcribe_status diar_stream_advance(DiarStreamScratch &                           sc,
                                      const SortformerHParams &                     hp,
                                      const transcribe::parakeet::ParakeetHParams & chp,
                                      const transcribe::parakeet::ParakeetWeights & conformer,
                                      const SortformerWeights &                     w,
                                      const char *                                  backend,
                                      ggml_backend_sched_t                          sched,
                                      int                                           n_threads,
                                      const SortformerStreamParams &                P,
                                      const DiarMelView &                           mel,
                                      int64_t                                       feat_len,
                                      transcribe::SessionCore *                     abort_session);

// Oldest mel frame the next chunk window reads.
int64_t diar_stream_keep_from(const DiarStreamScratch & sc, const SortformerStreamParams & P, int sub);

// Full streaming AOSC/FIFO diarization forward over a precomputed mel
// buffer (row-major [n_mels, n_frames]), on the caller's scheduler. On
// success sc.stream.total_preds holds the accumulated row-major
// [total_n, n_spk] probs (trim to ceil(n_frames / subsampling) frames;
// see run_streaming in model.cpp). abort_session is polled per chunk when
// non-null. Defined in model.cpp.
transcribe_status run_diar_streaming_core(DiarStreamScratch &                           sc,
                                          const SortformerHParams &                     hp,
                                          const transcribe::parakeet::ParakeetHParams & chp,
                                          const transcribe::parakeet::ParakeetWeights & conformer,
                                          const SortformerWeights &                     w,
                                          const char *                                  backend,
                                          ggml_backend_sched_t                          sched,
                                          int                                           n_threads,
                                          const SortformerStreamParams &                P,
                                          const float *                                 mel_buf,
                                          int                                           mel_n_mels,
                                          int                                           mel_n_frames,
                                          transcribe::SessionCore *                     abort_session);

}  // namespace transcribe::sortformer
