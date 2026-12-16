// arch/nemotron3_diar/nemotron3_diar.h - Nemotron-3-Diarization internal
// model / session types. An `encoder-diarizer` in the Streaming Sortformer
// lineage: feature stacking x8 -> 31-layer pre-LN RoPE Transformer over the
// [speaker cache | FIFO | chunk] concat -> encoder_proj -> x8 subpixel
// upsampler -> sigmoid head, producing T x 8 speaker activity at 10 ms. No
// tokenizer, no decoder, no text.
//
// DIARIZE role, run and push-audio stream: both drive NeMo's sync streaming
// loop (per-chunk step in model.cpp, AOSC/FIFO host state in stream.cpp).

#pragma once

#include "transcribe-backend.h"
#include "transcribe-diarize.h"
#include "transcribe-mel.h"
#include "transcribe-model.h"
#include "transcribe/nemotron3_diar.h"
#include "weights.h"

#include <cstdint>
#include <optional>
#include <vector>

struct ggml_context;
struct ggml_backend_buffer;
typedef struct ggml_backend_buffer * ggml_backend_buffer_t;

namespace transcribe::nemotron3_diar {

struct Nemotron3DiarModel final : public transcribe_model {
    Nemotron3DiarHParams hparams;
    Nemotron3DiarWeights weights;

    ggml_context *          ctx_meta = nullptr;
    transcribe::BackendPlan plan;
    ggml_backend_buffer_t   backend_buffer = nullptr;

    // F32 copies of the BF16 / F16 matmul weights (CPU default; see load()),
    // so every matmul runs with F32 activations like the fp32-compute
    // reference. The original tensors stay resident in backend_buffer.
    ggml_context *        f32_ctx    = nullptr;
    ggml_backend_buffer_t f32_buffer = nullptr;

    // Host copy of the learned AOSC silence embedding (compress runs on host).
    std::vector<float> sil_emb_host;

    // Encoder self-attention via ggml_flash_attn_ext (no mask); see load_weights().
    bool use_flash = false;

    std::optional<transcribe::MelFrontend> mel;

    Nemotron3DiarModel() = default;
    ~Nemotron3DiarModel() override;

    const transcribe::Tokenizer * tokenizer() const override { return nullptr; }
};

// Streaming operating point. Lengths in 80 ms encoder frames.
struct StreamParams {
    int   chunk_len                   = 340;
    int   chunk_left_context          = 0;
    int   chunk_right_context         = 40;
    int   fifo_len                    = 40;
    int   spkcache_len                = 264;
    int   spkcache_update_period      = 300;
    int   spkcache_sil_frames_per_spk = 1;
    float pred_score_threshold        = 0.25f;
    float scores_boost_latest         = 0.05f;
    float strong_boost_rate           = 0.75f;
    float weak_boost_rate             = 1.5f;
    float min_pos_scores_rate         = 0.5f;
    int   max_index                   = 99999;
};

// Resolve the operating point, lowest to highest precedence: GGUF-shipped
// default < public preset (DEFAULT keeps the GGUF cfg) <
// TRANSCRIBE_NEMOTRON3_DIAR_PRESET env (card names + "small"; validation
// hook). Defined in stream.cpp.
StreamParams resolve_stream_params(const Nemotron3DiarHParams & hp, transcribe_nemotron3_diar_preset preset);

// True when `preset` (read raw, see transcribe::enum_field_raw) is a valid
// transcribe_nemotron3_diar_preset value.
bool preset_is_valid(int preset);

// Host-side AOSC speaker cache + FIFO (NeMo StreamingSortformerState, sync,
// batch 1). Embeddings row-major [n, emb_dim] (512-dim pre_encode outputs);
// preds row-major [n, n_spk] at 80 ms.
struct StreamState {
    std::vector<float> spkcache;
    std::vector<float> spkcache_preds;
    int                spkcache_n = 0;
    bool               compressed = false;
    std::vector<float> fifo;
    std::vector<float> fifo_preds;
    int                fifo_n         = 0;
    int                compress_count = 0;

    // Chunk outputs at 10 ms not yet handed out, row-major [*, n_spk];
    // total_n counts every frame produced.
    std::vector<float> total_preds;
    int                total_n = 0;

    void reset() {
        spkcache.clear();
        spkcache_preds.clear();
        spkcache_n = 0;
        compressed = false;
        fifo.clear();
        fifo_preds.clear();
        fifo_n         = 0;
        compress_count = 0;
        total_preds.clear();
        total_n = 0;
    }
};

// NeMo streaming_update (sync branch, use_learnable_sil_emb=True). preds80 is
// the x8 average-pooled prediction over the whole [spkcache|fifo|chunk]
// concat ([T_concat, n_spk]); chunk_embs is the chunk's pre_encode output
// ([T_diar, emb_dim]). Does NOT touch total_preds (the caller appends the
// 10 ms chunk slice). Defined in stream.cpp.
void streaming_update(StreamState &              st,
                      const StreamParams &       p,
                      int                        n_spk,
                      int                        emb_dim,
                      const std::vector<float> & chunk_embs,
                      int                        T_diar,
                      const std::vector<float> & preds80,
                      int                        lc,
                      int                        rc,
                      const std::vector<float> & sil_emb);

// Per-recording streaming run: operating point, cache state, pending mel.
struct Utterance {
    StreamParams P;
    StreamState  st;

    // Mel frames not yet consumed, time-major [n, n_mels], starting at
    // global mel frame `mel_base`.
    std::vector<float> mel_tm;
    int64_t            mel_base   = 0;
    int64_t            mel_frames = 0;  // mel frames known so far
    int64_t            stt        = 0;  // next chunk start (global mel frame)
    int                chunk_idx  = 0;
};

struct Nemotron3DiarSession final : public transcribe_diarize_session {
    std::vector<float>   mel_buf;      // row-major [n_mels, n_frames]
    std::vector<float>   step_prev;    // [S+F, emb_dim] graph input
    std::vector<float>   step_mel;     // [T_diar, sub*n_mels] graph input
    std::vector<float>   step_embs;    // [T_diar, emb_dim] readback
    std::vector<float>   step_hi;      // [8*T_concat, n_spk] readback
    std::vector<float>   step_pooled;  // [T_concat, n_spk]
    std::vector<int32_t> positions;
    Utterance            utt;

    // Push-audio: PCM not yet turned into mel, from sample pcm_tail_base.
    std::vector<float> pcm_tail;
    int64_t            pcm_tail_base = 0;
    int64_t            pcm_received  = 0;
    std::vector<float> seg_mel;
    std::vector<float> dump_probs;  // whole-stream diar.probs, only while dumping

    Nemotron3DiarSession() = default;
    ~Nemotron3DiarSession() override;
};

}  // namespace transcribe::nemotron3_diar
