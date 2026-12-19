// arch/cohere_v2/cohere_v2.h - Cohere Transcribe 2 model and session types.
//
// INTERNAL to src/arch/cohere_v2/. Encoder-decoder: a Conformer encoder
// (RMSNorm, RoPE with per-head q/k norm, SwiGLU macaron FFNs, depthwise conv
// module) with two word-timestamp heads (CTC on block ctc_layer, boundary
// head on block wbh_layer), and a pre-RMSNorm transformer decoder (GQA
// self-attention with RoPE, cross-attention, SwiGLU) with a tied LM head.
//
// Reference (semantic source of truth): Transformers (cohere_asr_v2),
// models/cohere_asr_v2/{modeling,processing}_cohere_asr_v2.py and
// models/cohere_asr/feature_extraction_cohere_asr.py.
//
// Precision regime (Stage 4 decision): activations f32 everywhere; every
// BF16/F16 weight is promoted to F32 at load into its own buffer (exact
// upcast; ggml CPU's BF16 mul_mat rounds activations to BF16 and Metal's
// bf16 mul_mm loads src1 as bfloat); manual f32 attention; convolutions
// through F32 im2col / ssm_conv; RoPE tables built on the host with torch's
// f32 formula.

#pragma once

#include "ggml-backend.h"
#include "ggml.h"
#include "text.h"
#include "transcribe-backend.h"
#include "transcribe-load-common.h"
#include "transcribe-mel.h"
#include "transcribe-model.h"
#include "transcribe-session.h"
#include "weights.h"

#include <memory>
#include <optional>
#include <string>
#include <vector>

namespace transcribe::cohere_v2 {

void apply_family_invariants(transcribe_model & model);

// Debug dump level (TRANSCRIBE_COHERE_V2_DUMP_LEVEL, default full when
// TRANSCRIBE_DUMP_DIR is set). Mirrors the reference dumper's --tensors.
enum class DumpLevel { None = 0, Decoder = 1, Light = 2, Full = 3 };

// Self + cross attention caches of one decoder stream (one utterance or one
// long-form chunk). Self K [hd, n_ctx, n_kv_heads, n_layers] and V stored
// transposed [n_ctx, hd, n_kv_heads, n_layers]; cross K [hd, T, n_heads,
// n_layers], cross V [T, hd, n_heads, n_layers] (T = the valid encoder frames).
struct KvCache {
    ggml_context *        ctx     = nullptr;
    ggml_backend_buffer_t buffer  = nullptr;
    ggml_tensor *         self_k  = nullptr;
    ggml_tensor *         self_v  = nullptr;
    ggml_tensor *         cross_k = nullptr;
    ggml_tensor *         cross_v = nullptr;
    ggml_type             type    = GGML_TYPE_F32;
    int                   n_ctx   = 0;
    int                   T       = 0;

    bool init(ggml_backend_t backend, const HParams & hp, int n_ctx, int T, ggml_type type);
    void free();

    KvCache() = default;

    ~KvCache() { free(); }

    KvCache(const KvCache &)             = delete;
    KvCache & operator=(const KvCache &) = delete;
};

struct CohereV2Model final : public transcribe_model {
    HParams        hparams;
    Weights        weights;
    TextProcessor  text;
    ggml_context * ctx_meta = nullptr;

    transcribe::BackendPlan                plan;
    transcribe::load_common::WeightStorage weight_storage;

    // BF16/F16 -> F32 promoted weights (the weight slots point here).
    ggml_context *        f32_ctx    = nullptr;
    ggml_backend_buffer_t f32_buffer = nullptr;

    // BatchNorm eval scale/shift per encoder block.
    ggml_context *        bn_ctx    = nullptr;
    ggml_backend_buffer_t bn_buffer = nullptr;
    // Metadata of the packed q||k||v / gate||up views; their storage is the
    // weights' own buffer (aliased), so only this context is freed.
    ggml_context *        pack_ctx  = nullptr;

    // The main linear weights are block-quantized (a Q8_0 / K-quant preset);
    // set at load (weights_are_quantized in model.cpp).
    bool quantized_weights = false;

    std::optional<transcribe::MelFrontend> mel;

    CohereV2Model() = default;
    ~CohereV2Model() override;
};

struct CohereV2Session final : public transcribe_session {
    std::vector<float>                    mel_buf;
    // Decoder caches, reused across runs / chunks (index = batch stream).
    std::vector<std::unique_ptr<KvCache>> caches;

    CohereV2Session() = default;
    ~CohereV2Session() override;
};

}  // namespace transcribe::cohere_v2
