// arch/cohere_v2/decoder.h - Cohere Transcribe 2 decoder graphs.
//
// INTERNAL to src/arch/cohere_v2/. One graph builder serves the single path
// and the offline batch: it takes a list of streams (each with its own self
// and cross KV caches) and n_tok new tokens per stream. Row-independent ops
// (embedding, norms, projections, MLP, LM head) run once over all streams'
// rows; attention runs per stream with exactly the shapes a single stream
// has (its own self-KV length, its own valid encoder frames), so a batched
// CPU decode is byte-identical to the serial one by construction (see the
// note on force_vec_dot).
//
// Reference: M CohereAsrV2Decoder / DecoderLayer / SelfAttention /
// CrossAttention / DecoderMLP (modeling_cohere_asr_v2.py).

#pragma once

#include "cohere_v2.h"

#include <string>
#include <utility>
#include <vector>

struct ggml_context;
struct ggml_tensor;
struct ggml_cgraph;

namespace transcribe::cohere_v2 {

// Cross K/V of one stream: k_norm(k_proj(enc)), v_proj(enc) per layer, from
// the enc_dec projection of the T valid encoder frames (input [D, T]).
struct CrossKvGraph {
    ggml_cgraph * graph  = nullptr;
    ggml_tensor * enc_in = nullptr;  // [D, T]
};

CrossKvGraph build_cross_kv_graph(ggml_context * ctx, const Weights & w, const HParams & hp, KvCache & cache);

struct DecStream {
    KvCache * cache  = nullptr;
    int       n_past = 0;  // tokens already in the self cache
};

struct DecodeOptions {
    int  n_tok         = 1;  // new tokens per stream (all streams share n_past when n_tok > 1)
    // Feed every projection a padded-stride (non-contiguous) view of its
    // activations, which makes ggml-cpu skip llamafile sgemm and take its
    // per-element vec_dot path. Where llamafile is built in, its F32 sgemm
    // takes contiguous src1 with >= 4 rows on ARM (any row count on x86) and
    // accumulates each dot product in a different order than vec_dot, so a
    // 1-token step of one stream (vec_dot) would round differently from the
    // same row in a batch of >= 4 streams (sgemm). model.cpp sets this for
    // multi-stream steps with fewer than 4 tokens per stream on the CPU
    // backend when that split exists; prefill (>= 4 rows per stream) takes
    // the same kernel alone and batched. Values are otherwise unaffected.
    bool force_vec_dot = false;
    bool dumps_decoder = false;  // prefill dumps: token_emb, block outs, out_before_head, logits_raw
    bool dumps_full    = false;  // + dec.block.<i>.mlp.swiglu
    // GPU greedy steps (n_tok == 1): a step graph whose shapes do not depend
    // on the position, so one graph serves every step of a decode (built and
    // allocated once, inputs refilled per step). The new K row and V column
    // are written with set_rows at input indices, and self-attention spans
    // the whole cache (static_kv = its n_ctx) with the positions after the
    // current one masked to -inf (their softmax weight is exactly 0). The
    // softmax and the V product then reduce over n_ctx instead of n_past + 1
    // values, a different summation order, and RoPE is ggml's fused NEOX op
    // (its own f32 cos / sin) instead of the torch-formula tables: GPU
    // backends only. The CPU keeps the exact-length per-step graph (the
    // reference-dtype parity path).
    int  static_kv     = 0;
    // static_kv graphs: attend over the first static_window cache rows only
    // (0 = the whole cache). The caller picks a power-of-two window covering
    // every stream's n_past + 1 and rebuilds the step graph when it grows; the
    // rows past n_past are masked, so only the reduction length changes.
    int  static_window = 0;
};

struct DecodeGraph {
    ggml_cgraph * graph       = nullptr;
    ggml_tensor * tokens      = nullptr;  // [n_tok * B] i32 (stream-major)
    ggml_tensor * rope_cos    = nullptr;  // [hd, n_tok * B]
    ggml_tensor * rope_sin    = nullptr;
    ggml_tensor * causal_mask = nullptr;  // [n_past + n_tok, n_tok] when n_tok > 1
    ggml_tensor * logits      = nullptr;  // [vocab, n_tok * B]
    ggml_tensor * argmax      = nullptr;  // [n_tok * B] i32

    // static_kv graphs: the RoPE positions (i32 [B]) and, per stream, the K
    // row index (i64 [1]), the V element indices (i64 [hd * n_kv_heads]) and
    // the self-attention mask [n_ctx, 1].
    ggml_tensor *              rope_pos = nullptr;
    std::vector<ggml_tensor *> k_idx, v_idx, kv_mask;

    std::vector<std::pair<std::string, ggml_tensor *>> dumps;
};

DecodeGraph build_decode_graph(ggml_context *                 ctx,
                               const Weights &                w,
                               const HParams &                hp,
                               const std::vector<DecStream> & streams,
                               const DecodeOptions &          opt);

// Uploads tokens (stream-major, n_tok per stream), RoPE rows for each
// stream's positions n_past .. n_past + n_tok - 1, and the causal mask.
void fill_decode_inputs(const DecodeGraph &            dg,
                        const HParams &                hp,
                        const std::vector<DecStream> & streams,
                        int                            n_tok,
                        const std::vector<int32_t> &   tokens);

// static_kv graphs: tokens, RoPE positions (each stream's n_past), the cache
// write indices and the masks.
void fill_static_step_inputs(const DecodeGraph &            dg,
                             const HParams &                hp,
                             const std::vector<DecStream> & streams,
                             const std::vector<int32_t> &   tokens);

}  // namespace transcribe::cohere_v2
