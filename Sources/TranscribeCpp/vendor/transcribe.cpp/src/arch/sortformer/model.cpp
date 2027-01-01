// arch/sortformer/model.cpp - Sortformer (encoder-diarizer) load / run /
// Arch instance. The 17-layer NEST FastConformer encoder is the same NeMo
// ConformerEncoder Parakeet ports, so it reuses parakeet::build_encoder_graph
// verbatim (constructed from a ParakeetWeights populated with only the
// pre_encode + block slots). This file adds the Sortformer-specific graph:
// encoder_proj (512->192) -> 18x post-LN Transformer -> diar sigmoid head,
// producing a T x 4 speaker-activity matrix.

#include "../parakeet/encoder.h"
#include "../parakeet/weights.h"
#include "conformer/conformer.h"
#include "ggml.h"
#include "gguf.h"
#include "sortformer.h"
#include "transcribe-abi.h"
#include "transcribe-arch.h"
#include "transcribe-backend.h"
#include "transcribe-batch-util.h"
#include "transcribe-debug.h"
#include "transcribe-flash-policy.h"
#include "transcribe-load-common.h"
#include "transcribe-loader.h"
#include "transcribe-log.h"
#include "transcribe-mel.h"

#include <algorithm>
#include <cmath>
#include <cstddef>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <memory>
#include <string>
#include <vector>

namespace transcribe::sortformer {

extern const Arch arch;

namespace pk   = transcribe::parakeet;
namespace conf = transcribe::conformer;

static constexpr float kBnEps              = 1e-5f;
static constexpr char  k_default_variant[] = "diar_streaming_sortformer_4spk-v2.1";

SortformerModel::~SortformerModel() {
    if (bn_fused_ctx != nullptr) {
        ggml_free(bn_fused_ctx);
    }
    if (bn_fused_buffer != nullptr) {
        transcribe::safe_buffer_free(bn_fused_buffer);
    }
    if (ctx_meta != nullptr) {
        ggml_free(ctx_meta);
    }
    weight_storage.reset();
    for (auto it = plan.scheduler_list.rbegin(); it != plan.scheduler_list.rend(); ++it) {
        transcribe::safe_backend_free(*it);
    }
    plan.scheduler_list.clear();
    plan.primary = nullptr;
}

DiarStreamScratch::~DiarStreamScratch() {
    if (compute_ctx != nullptr) {
        ggml_free(compute_ctx);
    }
}

namespace {

// Map the Sortformer hparams onto the parakeet encoder hparams that
// build_encoder_graph reads. The FastConformer is NeMo's ConformerEncoder
// with xscaling=True, rel_pos self-attention, batch_norm conv, use_bias,
// full (offline) attention.
void fill_conformer_hp(const SortformerHParams & s, pk::ParakeetHParams & p) {
    p.enc_n_layers             = s.enc_n_layers;
    p.enc_d_model              = s.enc_d_model;
    p.enc_n_heads              = s.enc_n_heads;
    p.enc_d_ff                 = s.enc_d_ff;
    p.enc_conv_kernel          = s.enc_conv_kernel;
    p.enc_subsampling_factor   = s.enc_subsampling_factor;
    p.enc_subsampling_channels = s.enc_subsampling_channels;
    p.enc_pos_emb_max_len      = s.enc_pos_emb_max_len;
    p.enc_use_bias             = true;
    p.enc_xscaling             = true;  // NEST FastConformer uses xscaling
    p.enc_att_context_left     = -1;
    p.enc_att_context_right    = -1;
    p.enc_att_context_style    = pk::ParakeetHParams::AttContextStyle::Regular;
    p.enc_conv_context_left    = -1;
    p.enc_conv_context_right   = -1;
    p.enc_conv_norm_type       = pk::ParakeetHParams::ConvNormType::BatchNorm;

    // Frontend fields build_encoder_graph's pre_encode geometry reads.
    p.fe_num_mels     = s.fe_num_mels;
    p.fe_sample_rate  = s.fe_sample_rate;
    p.fe_n_fft        = s.fe_n_fft;
    p.fe_win_length   = s.fe_win_length;
    p.fe_hop_length   = s.fe_hop_length;
    p.fe_normalize    = s.fe_normalize;
    p.fe_dither       = s.fe_dither;
    p.fe_pre_emphasis = s.fe_pre_emphasis;
}

// Populate ONLY the pre_encode + block slots of a ParakeetWeights from the
// GGUF (the conformer). Predictor / joint / head stay empty. Mirrors the
// encoder portion of build_parakeet_weights (identical tensor names).
// `prefix` (nullable, standalone default "") namespaces every tensor name
// for the multitalker bundle case.
transcribe_status load_conformer_weights(ggml_context *              ctx,
                                         const pk::ParakeetHParams & hp,
                                         pk::ParakeetWeights &       w,
                                         const char *                prefix = nullptr) {
    const char * pfx = (prefix != nullptr) ? prefix : "";
    char         name[160];
    auto         get = [&](const char * nm) -> ggml_tensor * {
        char full[192];
        std::snprintf(full, sizeof(full), "%s%s", pfx, nm);
        ggml_tensor * t = ggml_get_tensor(ctx, full);
        if (t == nullptr) {
            log_msg(TRANSCRIBE_LOG_LEVEL_ERROR, "sortformer: missing conformer tensor %s", full);
        }
        return t;
    };
#define G(dst, nm)                      \
    do {                                \
        (dst) = get(nm);                \
        if ((dst) == nullptr)           \
            return TRANSCRIBE_ERR_GGUF; \
    } while (0)
#define GL(dst, fmt, i)                            \
    do {                                           \
        std::snprintf(name, sizeof(name), fmt, i); \
        G(dst, name);                              \
    } while (0)

    auto & pe = w.pre_encode;
    G(pe.conv0_w, "enc.pre_encode.conv.0.weight");
    G(pe.conv0_b, "enc.pre_encode.conv.0.bias");
    G(pe.conv2_w, "enc.pre_encode.conv.2.weight");
    G(pe.conv2_b, "enc.pre_encode.conv.2.bias");
    G(pe.conv3_w, "enc.pre_encode.conv.3.weight");
    G(pe.conv3_b, "enc.pre_encode.conv.3.bias");
    G(pe.conv5_w, "enc.pre_encode.conv.5.weight");
    G(pe.conv5_b, "enc.pre_encode.conv.5.bias");
    G(pe.conv6_w, "enc.pre_encode.conv.6.weight");
    G(pe.conv6_b, "enc.pre_encode.conv.6.bias");
    G(pe.out_w, "enc.pre_encode.out.weight");
    G(pe.out_b, "enc.pre_encode.out.bias");

    w.blocks.assign(static_cast<size_t>(hp.enc_n_layers), pk::ParakeetBlock{});
    for (int i = 0; i < hp.enc_n_layers; ++i) {
        auto & b = w.blocks[static_cast<size_t>(i)];
        GL(b.norm_ff1_w, "enc.blocks.%d.norm_ff1.weight", i);
        GL(b.norm_ff1_b, "enc.blocks.%d.norm_ff1.bias", i);
        GL(b.ff1_lin1_w, "enc.blocks.%d.ff1.linear1.weight", i);
        GL(b.ff1_lin2_w, "enc.blocks.%d.ff1.linear2.weight", i);
        GL(b.norm_attn_w, "enc.blocks.%d.norm_attn.weight", i);
        GL(b.norm_attn_b, "enc.blocks.%d.norm_attn.bias", i);
        GL(b.attn_q_w, "enc.blocks.%d.attn.linear_q.weight", i);
        GL(b.attn_k_w, "enc.blocks.%d.attn.linear_k.weight", i);
        GL(b.attn_v_w, "enc.blocks.%d.attn.linear_v.weight", i);
        GL(b.attn_out_w, "enc.blocks.%d.attn.linear_out.weight", i);
        GL(b.attn_pos_w, "enc.blocks.%d.attn.linear_pos.weight", i);
        GL(b.attn_pos_u, "enc.blocks.%d.attn.pos_bias_u", i);
        GL(b.attn_pos_v, "enc.blocks.%d.attn.pos_bias_v", i);
        GL(b.norm_conv_w, "enc.blocks.%d.norm_conv.weight", i);
        GL(b.norm_conv_b, "enc.blocks.%d.norm_conv.bias", i);
        GL(b.conv_pw1_w, "enc.blocks.%d.conv.pointwise1.weight", i);
        GL(b.conv_dw_w, "enc.blocks.%d.conv.depthwise.weight", i);
        GL(b.conv_pw2_w, "enc.blocks.%d.conv.pointwise2.weight", i);
        GL(b.conv_bn_w, "enc.blocks.%d.conv.bn.weight", i);
        GL(b.conv_bn_b, "enc.blocks.%d.conv.bn.bias", i);
        GL(b.conv_bn_rm, "enc.blocks.%d.conv.bn.running_mean", i);
        GL(b.conv_bn_rv, "enc.blocks.%d.conv.bn.running_var", i);
        GL(b.norm_ff2_w, "enc.blocks.%d.norm_ff2.weight", i);
        GL(b.norm_ff2_b, "enc.blocks.%d.norm_ff2.bias", i);
        GL(b.ff2_lin1_w, "enc.blocks.%d.ff2.linear1.weight", i);
        GL(b.ff2_lin2_w, "enc.blocks.%d.ff2.linear2.weight", i);
        GL(b.norm_out_w, "enc.blocks.%d.norm_out.weight", i);
        GL(b.norm_out_b, "enc.blocks.%d.norm_out.bias", i);
        // use_bias=true: linear + conv biases (linear_pos stays bias-free).
        GL(b.ff1_lin1_b, "enc.blocks.%d.ff1.linear1.bias", i);
        GL(b.ff1_lin2_b, "enc.blocks.%d.ff1.linear2.bias", i);
        GL(b.attn_q_b, "enc.blocks.%d.attn.linear_q.bias", i);
        GL(b.attn_k_b, "enc.blocks.%d.attn.linear_k.bias", i);
        GL(b.attn_v_b, "enc.blocks.%d.attn.linear_v.bias", i);
        GL(b.attn_out_b, "enc.blocks.%d.attn.linear_out.bias", i);
        GL(b.conv_pw1_b, "enc.blocks.%d.conv.pointwise1.bias", i);
        GL(b.conv_dw_b, "enc.blocks.%d.conv.depthwise.bias", i);
        GL(b.conv_pw2_b, "enc.blocks.%d.conv.pointwise2.bias", i);
        GL(b.ff2_lin1_b, "enc.blocks.%d.ff2.linear1.bias", i);
        GL(b.ff2_lin2_b, "enc.blocks.%d.ff2.linear2.bias", i);
    }
#undef G
#undef GL
    return TRANSCRIBE_OK;
}

// Fuse the conformer BatchNorm into scale + bias tensors (parakeet's
// build_encoder_graph consumes conv_bn_fused_scale/bias, not the raw BN).
// The fused tensors are allocated on `alloc_backend`; the caller owns and
// frees *out_ctx / *out_buffer. Must run AFTER tensor data is uploaded.
transcribe_status fuse_conformer_bn_core(std::vector<pk::ParakeetBlock> & blocks,
                                         int64_t                          d,
                                         ggml_backend_t                   alloc_backend,
                                         ggml_context **                  out_ctx,
                                         ggml_backend_buffer_t *          out_buffer) {
    const size_t n_blocks = blocks.size();
    if (n_blocks == 0) {
        return TRANSCRIBE_OK;
    }
    const size_t tensor_bytes = static_cast<size_t>(d) * sizeof(float);

    const size_t     ctx_size = n_blocks * 2 * ggml_tensor_overhead() + 256;
    ggml_init_params params   = { ctx_size, nullptr, /*no_alloc=*/true };
    *out_ctx                  = ggml_init(params);
    if (*out_ctx == nullptr) {
        return TRANSCRIBE_ERR_OOM;
    }
    for (size_t i = 0; i < n_blocks; ++i) {
        auto & b              = blocks[i];
        b.conv_bn_fused_scale = ggml_new_tensor_1d(*out_ctx, GGML_TYPE_F32, d);
        b.conv_bn_fused_bias  = ggml_new_tensor_1d(*out_ctx, GGML_TYPE_F32, d);
    }
    *out_buffer = ggml_backend_alloc_ctx_tensors(*out_ctx, alloc_backend);
    if (*out_buffer == nullptr) {
        return TRANSCRIBE_ERR_OOM;
    }
    std::vector<float> bn_w(d), bn_b(d), rm(d), rv(d), fused_s(d), fused_b(d);
    for (size_t i = 0; i < n_blocks; ++i) {
        auto & b = blocks[i];
        ggml_backend_tensor_get(b.conv_bn_w, bn_w.data(), 0, tensor_bytes);
        ggml_backend_tensor_get(b.conv_bn_b, bn_b.data(), 0, tensor_bytes);
        ggml_backend_tensor_get(b.conv_bn_rm, rm.data(), 0, tensor_bytes);
        ggml_backend_tensor_get(b.conv_bn_rv, rv.data(), 0, tensor_bytes);
        for (int64_t c = 0; c < d; ++c) {
            const float s = bn_w[c] / std::sqrt(rv[c] + kBnEps);
            fused_s[c]    = s;
            fused_b[c]    = bn_b[c] - rm[c] * s;
        }
        ggml_backend_tensor_set(b.conv_bn_fused_scale, fused_s.data(), 0, tensor_bytes);
        ggml_backend_tensor_set(b.conv_bn_fused_bias, fused_b.data(), 0, tensor_bytes);
    }
    return TRANSCRIBE_OK;
}

transcribe_status fuse_conformer_bn(SortformerModel & m) {
    return fuse_conformer_bn_core(m.conformer.blocks, m.conformer_hp.enc_d_model, m.plan.scheduler_list.back(),
                                  &m.bn_fused_ctx, &m.bn_fused_buffer);
}

// ---- diar-head graph helpers ----

ggml_tensor * layer_norm(ggml_context * ctx, ggml_tensor * x, ggml_tensor * w, ggml_tensor * b) {
    x = ggml_norm(ctx, x, 1e-5f);
    x = ggml_mul(ctx, x, w);
    x = ggml_add(ctx, x, b);
    return x;
}

ggml_tensor * linear(ggml_context * ctx, ggml_tensor * W, ggml_tensor * x, ggml_tensor * b) {
    ggml_tensor * y = ggml_mul_mat(ctx, W, x);
    if (b != nullptr) {
        y = ggml_add(ctx, y, b);
    }
    return y;
}

// One post-LN Transformer encoder block (no positional encoding, full
// attention). x ne = [d, T].
ggml_tensor * tf_block(ggml_context * ctx, const SortformerTfBlock & b, ggml_tensor * x, int d, int n_head, int T) {
    const int   head_dim   = d / n_head;
    const float attn_scale = std::sqrt(std::sqrt(static_cast<float>(head_dim)));
    const float inv_scale  = 1.0f / attn_scale;

    ggml_tensor * residual = x;

    ggml_tensor * q = linear(ctx, b.attn_q_w, x, b.attn_q_b);
    ggml_tensor * k = linear(ctx, b.attn_k_w, x, b.attn_k_b);
    ggml_tensor * v = linear(ctx, b.attn_v_w, x, b.attn_v_b);

    q = ggml_cont(ctx, ggml_permute(ctx, ggml_reshape_3d(ctx, q, head_dim, n_head, T), 0, 2, 1, 3));  // [hd,T,H]
    k = ggml_cont(ctx, ggml_permute(ctx, ggml_reshape_3d(ctx, k, head_dim, n_head, T), 0, 2, 1, 3));  // [hd,T,H]
    v = ggml_cont(ctx, ggml_permute(ctx, ggml_reshape_3d(ctx, v, head_dim, n_head, T), 0, 2, 1, 3));  // [hd,T,H]

    // NeMo pre-divides q and k by sqrt(sqrt(head_dim)); scores = q.k^T / sqrt(head_dim).
    q = ggml_scale(ctx, q, inv_scale);
    k = ggml_scale(ctx, k, inv_scale);

    ggml_tensor * kq = ggml_mul_mat(ctx, k, q);                                      // [T_k, T_q, H]
    kq               = ggml_soft_max(ctx, kq);                                       // softmax over keys (ne0)

    ggml_tensor * v_t     = ggml_cont(ctx, ggml_permute(ctx, v, 1, 0, 2, 3));        // [T, hd, H]
    ggml_tensor * ctx_out = ggml_mul_mat(ctx, v_t, kq);                              // [hd, T_q, H]
    ctx_out               = ggml_cont(ctx, ggml_permute(ctx, ctx_out, 0, 2, 1, 3));  // [hd, H, T]
    ctx_out               = ggml_reshape_2d(ctx, ctx_out, d, T);                     // [d, T]

    ggml_tensor * attn_out = linear(ctx, b.attn_o_w, ctx_out, b.attn_o_b);

    // residual + LN1 (post-LN)
    x = ggml_add(ctx, attn_out, residual);
    x = layer_norm(ctx, x, b.norm1_w, b.norm1_b);

    // FFN: dense_in -> relu -> dense_out, residual + LN2
    ggml_tensor * res2 = x;
    ggml_tensor * f    = linear(ctx, b.ff_in_w, x, b.ff_in_b);
    f                  = ggml_relu(ctx, f);
    f                  = linear(ctx, b.ff_out_w, f, b.ff_out_b);
    x                  = ggml_add(ctx, f, res2);
    x                  = layer_norm(ctx, x, b.norm2_w, b.norm2_b);
    return x;
}

// ---- Streaming two-phase graph helpers ----
//
// The FastConformer is reused via the family-agnostic conf:: primitives so
// the streaming path can split pre_encode (Graph A) from the block stack
// (Graph B) without touching parakeet. sf_*_view mirror the static
// to_view() helpers in parakeet/encoder.cpp; sf_conv_policy mirrors the
// policy build in build_encoder_graph (offline subsample, no causal).

conf::ConvPolicy sf_conv_policy(const char * backend) {
    conf::ConvPolicy policy{};
    policy.direct_pw          = conf::detect_direct_pw(backend);
    // Parakeet block/pre_encode depthwise defaults (encoder.cpp:50-66).
    policy.direct_dw_in_block = conf::resolve_conv_direct("TRANSCRIBE_CONV_DIRECT_DW", "TRANSCRIBE_CONV_NO_DIRECT_DW",
                                                          /*backend_default=*/true);
    const bool is_metal =
        backend != nullptr && (std::strstr(backend, "Metal") != nullptr || std::strstr(backend, "metal") != nullptr);
    policy.direct_dw_in_pre_encode = conf::resolve_conv_direct(
        "TRANSCRIBE_CONV_DIRECT_DW", "TRANSCRIBE_CONV_NO_DIRECT_DW", /*backend_default=*/!is_metal);
    policy.causal_pre_encode = false;  // NEST offline subsample (Regular att)
    return policy;
}

conf::PreEncodeView sf_pre_view(const pk::ParakeetPreEncode & pe) {
    conf::PreEncodeView v;
    v.conv0_w = pe.conv0_w;
    v.conv0_b = pe.conv0_b;
    v.conv2_w = pe.conv2_w;
    v.conv2_b = pe.conv2_b;
    v.conv3_w = pe.conv3_w;
    v.conv3_b = pe.conv3_b;
    v.conv5_w = pe.conv5_w;
    v.conv5_b = pe.conv5_b;
    v.conv6_w = pe.conv6_w;
    v.conv6_b = pe.conv6_b;
    v.out_w   = pe.out_w;
    v.out_b   = pe.out_b;
    return v;
}

conf::BlockView sf_block_view(const pk::ParakeetBlock & b) {
    conf::BlockView v;
    v.norm_ff1_w          = b.norm_ff1_w;
    v.norm_ff1_b          = b.norm_ff1_b;
    v.ff1_lin1_w          = b.ff1_lin1_w;
    v.ff1_lin1_b          = b.ff1_lin1_b;
    v.ff1_lin2_w          = b.ff1_lin2_w;
    v.ff1_lin2_b          = b.ff1_lin2_b;
    v.norm_attn_w         = b.norm_attn_w;
    v.norm_attn_b         = b.norm_attn_b;
    v.attn_q_w            = b.attn_q_w;
    v.attn_q_b            = b.attn_q_b;
    v.attn_k_w            = b.attn_k_w;
    v.attn_k_b            = b.attn_k_b;
    v.attn_v_w            = b.attn_v_w;
    v.attn_v_b            = b.attn_v_b;
    v.attn_out_w          = b.attn_out_w;
    v.attn_out_b          = b.attn_out_b;
    v.attn_pos_w          = b.attn_pos_w;
    v.attn_pos_u          = b.attn_pos_u;
    v.attn_pos_v          = b.attn_pos_v;
    v.norm_conv_w         = b.norm_conv_w;
    v.norm_conv_b         = b.norm_conv_b;
    v.conv_pw1_w          = b.conv_pw1_w;
    v.conv_pw1_b          = b.conv_pw1_b;
    v.conv_dw_w           = b.conv_dw_w;
    v.conv_dw_b           = b.conv_dw_b;
    v.conv_pw2_w          = b.conv_pw2_w;
    v.conv_pw2_b          = b.conv_pw2_b;
    v.conv_bn_fused_scale = b.conv_bn_fused_scale;
    v.conv_bn_fused_bias  = b.conv_bn_fused_bias;
    v.conv_ln_w           = b.conv_bn_w;
    v.conv_ln_b           = b.conv_bn_b;
    v.norm_ff2_w          = b.norm_ff2_w;
    v.norm_ff2_b          = b.norm_ff2_b;
    v.ff2_lin1_w          = b.ff2_lin1_w;
    v.ff2_lin1_b          = b.ff2_lin1_b;
    v.ff2_lin2_w          = b.ff2_lin2_w;
    v.ff2_lin2_b          = b.ff2_lin2_b;
    v.norm_out_w          = b.norm_out_w;
    v.norm_out_b          = b.norm_out_b;
    return v;
}

// Host sinusoidal rel-pos table [pos_len, d_model], shared by the offline
// and streaming paths.
void fill_rel_pos_emb(std::vector<float> & buf, std::vector<float> & div_term, int pos_len, int d_model) {
    const int   zero_index = (pos_len - 1) / 2;
    const float ln_10000   = std::log(10000.0f);
    buf.assign(static_cast<size_t>(pos_len) * d_model, 0.0f);
    div_term.resize(static_cast<size_t>(d_model / 2));
    for (int kk = 0; kk < d_model / 2; ++kk) {
        div_term[static_cast<size_t>(kk)] =
            std::exp(static_cast<float>(2 * kk) * (-ln_10000 / static_cast<float>(d_model)));
    }
    for (int i = 0; i < pos_len; ++i) {
        const float pos = static_cast<float>(zero_index - i);
        float *     row = buf.data() + static_cast<size_t>(i) * d_model;
        for (int kk = 0; kk < d_model / 2; ++kk) {
            const float div = div_term[static_cast<size_t>(kk)];
            row[2 * kk]     = std::sin(pos * div);
            row[2 * kk + 1] = std::cos(pos * div);
        }
    }
}

// Graph A: pre_encode over one mel window [n_mels, M] -> [enc_d_model, T_diar].
struct PreEncodeBuild {
    ggml_cgraph * graph  = nullptr;
    ggml_tensor * mel_in = nullptr;
    ggml_tensor * out    = nullptr;
};

PreEncodeBuild build_pre_encode_graph(ggml_context *                ctx,
                                      const pk::ParakeetHParams &   chp,
                                      const pk::ParakeetPreEncode & pe,
                                      const char *                  backend,
                                      int                           M) {
    PreEncodeBuild b{};
    const int      n_mels = chp.fe_num_mels;
    ggml_tensor *  mel_in = ggml_new_tensor_4d(ctx, GGML_TYPE_F32, M, n_mels, 1, 1);
    ggml_set_name(mel_in, "chunk.mel.in");
    ggml_set_input(mel_in);
    const conf::ConvPolicy policy = sf_conv_policy(backend);
    ggml_tensor * out = conf::build_pre_encode(ctx, sf_pre_view(pe), mel_in, policy,
                                               /*name_prefix=*/"chunk.pre_encode", /*error_tag=*/"sortformer", nullptr);
    if (out == nullptr) {
        return b;
    }
    ggml_cgraph * graph = ggml_new_graph_custom(ctx, 8192, false);
    ggml_build_forward_expand(graph, out);
    b.graph  = graph;
    b.mel_in = mel_in;
    b.out    = out;
    return b;
}

// Graph B: [enc_d_model, T_concat] concat -> xscale -> 17 conformer blocks ->
// encoder_proj -> 18 post-LN transformer -> diar head -> preds [n_spk, T_concat].
struct StreamInferBuild {
    ggml_cgraph * graph      = nullptr;
    ggml_tensor * concat_in  = nullptr;
    ggml_tensor * pos_emb_in = nullptr;
    ggml_tensor * preds      = nullptr;
};

StreamInferBuild build_stream_infer_graph(ggml_context *              ctx,
                                          const SortformerHParams &   hp,
                                          const pk::ParakeetHParams & chp,
                                          const pk::ParakeetWeights & conformer,
                                          const SortformerWeights &   w,
                                          const char *                backend,
                                          int                         T_concat) {
    StreamInferBuild b{};
    const int        ed        = chp.enc_d_model;
    ggml_tensor *    concat_in = ggml_new_tensor_2d(ctx, GGML_TYPE_F32, ed, T_concat);
    ggml_set_name(concat_in, "stream.concat.in");
    ggml_set_input(concat_in);

    // xscaling (NEST FastConformer, applied on the concat, not stored in cache).
    ggml_tensor * x = ggml_scale(ctx, concat_in, std::sqrt(static_cast<float>(ed)));

    const int     pos_len    = 2 * T_concat - 1;
    ggml_tensor * pos_emb_in = ggml_new_tensor_2d(ctx, GGML_TYPE_F32, ed, pos_len);
    ggml_set_name(pos_emb_in, "stream.pos_emb.in");
    ggml_set_input(pos_emb_in);

    conf::BlockParams bp{};
    bp.d_model         = ed;
    bp.n_head          = chp.enc_n_heads;
    bp.conv_kernel     = chp.enc_conv_kernel;
    bp.kv_type         = GGML_TYPE_F32;
    bool enc_use_flash = true, dec_use_flash = false;
    transcribe::flash::apply_env_overrides(enc_use_flash, dec_use_flash);
    bp.use_flash          = enc_use_flash;
    bp.policy             = sf_conv_policy(backend);
    bp.att_context_left   = -1;  // full (offline) attention over the concat
    bp.att_context_right  = -1;
    bp.att_context_style  = conf::BlockParams::AttContextStyle::Regular;
    bp.conv_context_left  = -1;
    bp.conv_context_right = -1;
    bp.conv_norm_type     = conf::BlockParams::ConvNormType::BatchNorm;

    for (int i = 0; i < chp.enc_n_layers; ++i) {
        x = conf::build_conformer_block(ctx, x, pos_emb_in, sf_block_view(conformer.blocks[static_cast<size_t>(i)]),
                                        bp);
    }

    // encoder_proj (enc_d_model -> tf_d_model) then 18x post-LN transformer.
    ggml_tensor * t = linear(ctx, w.enc_proj_w, x, w.enc_proj_b);
    const int     d = hp.tf_d_model;
    for (int i = 0; i < hp.tf_n_layers; ++i) {
        t = tf_block(ctx, w.tf_blocks[static_cast<size_t>(i)], t, d, hp.tf_n_heads, T_concat);
    }

    // Diar head (forward_speaker_sigmoids). All frames valid in sync mode, so
    // the encoder_mask multiply is a no-op.
    ggml_tensor * h     = ggml_relu(ctx, t);
    h                   = linear(ctx, w.fc1_w, h, w.fc1_b);
    h                   = ggml_relu(ctx, h);
    ggml_tensor * s     = linear(ctx, w.single_spk_head_w, h, w.single_spk_head_b);
    ggml_tensor * preds = ggml_sigmoid(ctx, s);  // [n_spk, T_concat]

    ggml_cgraph * graph = ggml_new_graph_custom(ctx, 8192, false);
    ggml_build_forward_expand(graph, preds);
    b.graph      = graph;
    b.concat_in  = concat_in;
    b.pos_emb_in = pos_emb_in;
    b.preds      = preds;
    return b;
}

}  // namespace

transcribe_status load_header(Loader &                             loader,
                              const transcribe_model_load_params * params,
                              transcribe_model **                  out_model) {
    auto m       = std::make_unique<SortformerModel>();
    m->arch      = &arch;
    m->t_load_us = 0;

    m->variant = loader.variant().empty() ? k_default_variant : loader.variant();
    m->backend.clear();

    if (const transcribe_status st = read_sortformer_hparams(loader.gguf(), m->hparams); st != TRANSCRIBE_OK) {
        return st;
    }
    fill_conformer_hp(m->hparams, m->conformer_hp);

    m->roles = TRANSCRIBE_ROLE_DIARIZE;
    // The abort callback is honored (transcribe_diarize_set_abort_callback).
    transcribe::set_feature(m.get(), TRANSCRIBE_FEATURE_CANCELLATION, true);

    *out_model = m.release();
    return TRANSCRIBE_OK;
}

transcribe_status load_weights(Loader & loader, const transcribe_model_load_params * params, transcribe_model * model) {
    auto * m = static_cast<SortformerModel *>(model);

    // Mel front-end (NeMo AudioToMelSpectrogramPreprocessor; normalize=none).
    {
        transcribe::MelConfig cfg{};
        cfg.sample_rate       = m->hparams.fe_sample_rate;
        cfg.num_mels          = m->hparams.fe_num_mels;
        cfg.n_fft             = m->hparams.fe_n_fft;
        cfg.win_length        = m->hparams.fe_win_length;
        cfg.hop_length        = m->hparams.fe_hop_length;
        cfg.pre_emphasis      = m->hparams.fe_pre_emphasis;
        cfg.normalize         = m->hparams.fe_normalize;
        cfg.pad_mode          = "constant";
        // NeMo AudioToMelSpectrogramPreprocessor uses ceil(n/hop) framing;
        // the mel tensor is pad_to=16 padded but forward() trims it back to
        // the real length before the encoder, so feeding the ceil length is
        // the faithful path (see forward-map Frontend note).
        cfg.nemo_seq_len_ceil = true;
        m->mel.emplace(cfg);
    }

    gguf_init_params init_params{};
    init_params.no_alloc     = true;
    init_params.ctx          = &m->ctx_meta;
    gguf_context * gguf_data = gguf_init_from_file(loader.path().c_str(), init_params);
    if (gguf_data == nullptr) {
        return TRANSCRIBE_ERR_GGUF;
    }

    if (const transcribe_status st = load_conformer_weights(m->ctx_meta, m->conformer_hp, m->conformer);
        st != TRANSCRIBE_OK) {
        gguf_free(gguf_data);
        return st;
    }
    if (const transcribe_status st = build_sortformer_weights(m->ctx_meta, m->hparams, m->weights);
        st != TRANSCRIBE_OK) {
        gguf_free(gguf_data);
        return st;
    }

    const transcribe_backend_request backend_req = (params != nullptr) ? params->backend : TRANSCRIBE_BACKEND_AUTO;
    if (const transcribe_status st = transcribe::load_common::init_backends(
            backend_req, (params != nullptr) ? params->device : nullptr, "sortformer", m->plan);
        st != TRANSCRIBE_OK) {
        gguf_free(gguf_data);
        return st;
    }
    m->backend         = ggml_backend_name(m->plan.primary);
    m->primary_backend = m->plan.primary;

    if (const transcribe_status st = transcribe::load_common::load_weights(
            loader.path(), gguf_data, m->ctx_meta, m->plan, params, "sortformer", m->weight_storage);
        st != TRANSCRIBE_OK) {
        gguf_free(gguf_data);
        return st;
    }
    gguf_free(gguf_data);

    if (const transcribe_status st = fuse_conformer_bn(*m); st != TRANSCRIBE_OK) {
        return st;
    }

    return TRANSCRIBE_OK;
}

// ---- Embedded-diarizer surface (multitalker bundle; see sortformer.h) ----

transcribe_status init_embedded_diarizer(const gguf_context * gguf,
                                         ggml_context *       ctx_meta,
                                         const char *         tensor_prefix,
                                         SortformerEmbedded & out) {
    if (gguf == nullptr || ctx_meta == nullptr) {
        return TRANSCRIBE_ERR_INVALID_ARG;
    }
    if (const transcribe_status st = read_sortformer_hparams(gguf, out.hp); st != TRANSCRIBE_OK) {
        return st;
    }
    fill_conformer_hp(out.hp, out.conformer_hp);
    if (const transcribe_status st = load_conformer_weights(ctx_meta, out.conformer_hp, out.conformer, tensor_prefix);
        st != TRANSCRIBE_OK) {
        return st;
    }
    return build_sortformer_weights(ctx_meta, out.hp, out.weights, tensor_prefix);
}

transcribe_status fuse_embedded_diar_bn(SortformerEmbedded &    e,
                                        ggml_backend_t          backend,
                                        ggml_context **         out_ctx,
                                        ggml_backend_buffer_t * out_buffer) {
    return fuse_conformer_bn_core(e.conformer.blocks, e.conformer_hp.enc_d_model, backend, out_ctx, out_buffer);
}

// Lazily create the persistent multi-backend scheduler shared by the offline
// and streaming graphs.
static transcribe_status ensure_sched(SortformerSession * pc, SortformerModel * pm) {
    if (pc->sched == nullptr) {
        pc->sched = ggml_backend_sched_new(pm->plan.scheduler_list.data(), nullptr,
                                           static_cast<int>(pm->plan.scheduler_list.size()),
                                           /*graph_size=*/8192, /*parallel=*/false, /*op_offload=*/true);
        if (pc->sched == nullptr) {
            return TRANSCRIBE_ERR_BACKEND;
        }
    }
    return TRANSCRIBE_OK;
}

// Offline full-context forward. Builds the whole encoder + transformer + diar
// head over the entire mel and dumps the Stage-4 parity tensors (enc.* +
// diar.preds_offline). Invoked only when tensor dumping is active (the
// streaming path is the product); keeps the offline tensor gate green.
static transcribe_status run_offline_forward(SortformerSession * pc, SortformerModel * pm, int mel_n_frames) {
    if (pc->compute_ctx != nullptr) {
        ggml_free(pc->compute_ctx);
        pc->compute_ctx = nullptr;
    }
    {
        ggml_init_params ip{};
        ip.mem_size     = 16 * 1024 * 1024;
        ip.mem_buffer   = nullptr;
        ip.no_alloc     = true;
        pc->compute_ctx = ggml_init(ip);
        if (pc->compute_ctx == nullptr) {
            return TRANSCRIBE_ERR_OOM;
        }
    }
    ggml_context * ctx = pc->compute_ctx;

    pk::EncoderBuild eb =
        pk::build_encoder_graph(ctx, pm->conformer, pm->conformer_hp, mel_n_frames, GGML_TYPE_F32, pm->backend.c_str());
    if (eb.mel_in == nullptr || eb.out == nullptr || eb.graph == nullptr) {
        return TRANSCRIBE_ERR_GGUF;
    }
    const int T = static_cast<int>(eb.out->ne[1]);
    const int d = pm->hparams.tf_d_model;

    ggml_tensor * proj = linear(ctx, pm->weights.enc_proj_w, eb.out, pm->weights.enc_proj_b);
    ggml_tensor * x    = proj;
    for (int i = 0; i < pm->hparams.tf_n_layers; ++i) {
        x = tf_block(ctx, pm->weights.tf_blocks[static_cast<size_t>(i)], x, d, pm->hparams.tf_n_heads, T);
    }
    ggml_tensor * tf_out = x;

    ggml_tensor * h     = ggml_relu(ctx, tf_out);
    h                   = linear(ctx, pm->weights.fc1_w, h, pm->weights.fc1_b);
    h                   = ggml_relu(ctx, h);
    ggml_tensor * s     = linear(ctx, pm->weights.single_spk_head_w, h, pm->weights.single_spk_head_b);
    ggml_tensor * preds = ggml_sigmoid(ctx, s);

    ggml_build_forward_expand(eb.graph, preds);
    transcribe::debug::mark_tensor_for_dump(proj);
    transcribe::debug::mark_tensor_for_dump(tf_out);
    transcribe::debug::mark_tensor_for_dump(preds);

    if (const transcribe_status st = ensure_sched(pc, pm); st != TRANSCRIBE_OK) {
        return st;
    }
    ggml_backend_sched_reset(pc->sched);
    if (!TRANSCRIBE_ALLOC_SCHED_GRAPH(pc->sched, eb.graph, "sortformer")) {
        return TRANSCRIBE_ERR_OOM;
    }

    ggml_backend_tensor_set(eb.mel_in, pc->mel_buf.data(), 0, pc->mel_buf.size() * sizeof(float));
    transcribe::debug::dump_tensor("enc.mel.in", eb.mel_in, "frontend");

    if (eb.pos_emb_in != nullptr) {
        const int d_model = pm->conformer_hp.enc_d_model;
        const int pos_len = static_cast<int>(eb.pos_emb_in->ne[1]);
        fill_rel_pos_emb(pc->scratch.pos_buf, pc->scratch.pos_div_term, pos_len, d_model);
        ggml_backend_tensor_set(eb.pos_emb_in, pc->scratch.pos_buf.data(), 0,
                                pc->scratch.pos_buf.size() * sizeof(float));
    }

    transcribe::configure_sched_n_threads(pc->sched, pc->n_threads);
    if (ggml_backend_sched_graph_compute(pc->sched, eb.graph) != GGML_STATUS_SUCCESS) {
        log_msg(TRANSCRIBE_LOG_LEVEL_ERROR, "sortformer offline forward: graph_compute failed");
        return TRANSCRIBE_ERR_BACKEND;
    }

    transcribe::debug::dump_tensor("enc.fastconformer.out", eb.out, "encoder");
    transcribe::debug::dump_tensor("enc.encoder_proj.out", proj, "encoder");
    transcribe::debug::dump_tensor("enc.transformer.out", tf_out, "encoder");
    transcribe::debug::dump_tensor("diar.preds_offline", preds, "encoder");
    return TRANSCRIBE_OK;
}

// ---- Streaming AOSC/FIFO forward (the product path; also multitalker) ----
// Per chunk (NeMo streaming_feat_loader): Graph A pre_encode, Graph B over
// [spkcache|fifo|chunk], then the host streaming_update_sync.

namespace {

// Mel window [win_lo, win_hi); new frames end at `end`; lc / rc in diar
// frames; drop = pre-encode outputs to discard (external cadence).
struct DiarChunkGeom {
    int win_lo = 0, win_hi = 0, end = 0, lc = 0, rc = 0, drop = 0;
};

// feat_len < 0 (audio still arriving): only a full window within n_avail.
bool diar_next_chunk(const DiarStreamScratch &      sc,
                     const SortformerStreamParams & P,
                     int                            sub,
                     int64_t                        feat_len,
                     int64_t                        n_avail,
                     DiarChunkGeom &                g) {
    const int stt = sc.chunk_stt;
    if (feat_len < 0) {
        const int left_offset = std::min(P.chunk_left_context * sub, stt);
        g.end                 = stt + P.chunk_len * sub;
        g.win_lo              = stt - left_offset;
        g.win_hi              = g.end + P.chunk_right_context * sub;
        if (g.win_hi > n_avail) {
            return false;
        }
        g.lc   = (left_offset + sub / 2) / sub;
        g.rc   = P.chunk_right_context;
        g.drop = 0;
        return true;
    }
    const int fl = static_cast<int>(feat_len);
    if (stt >= fl) {
        return false;
    }
    g.lc   = 0;
    g.rc   = 0;
    g.drop = 0;
    if (P.feat_first_chunk > 0) {
        // NeMo CacheAwareStreamingAudioBuffer windows: first chunk is
        // feat_first_chunk fresh frames; later chunks prepend feat_cache
        // frames of real left context to chunk_len*sub new frames and drop
        // the duplicated pre-encode outputs.
        if (sc.chunk_idx == 0) {
            g.end    = std::min(P.feat_first_chunk, fl);
            g.win_lo = 0;
        } else {
            g.end    = std::min(stt + P.chunk_len * sub, fl);
            g.win_lo = std::max(0, stt - P.feat_cache);
            g.drop   = P.drop_pre_encode;
        }
        g.win_hi = g.end;
    } else {
        const int left_offset  = std::min(P.chunk_left_context * sub, stt);
        g.end                  = std::min(stt + P.chunk_len * sub, fl);
        const int right_offset = std::min(P.chunk_right_context * sub, fl - g.end);
        g.win_lo               = stt - left_offset;
        g.win_hi               = g.end + right_offset;
        // Diar-frame context: left_offset is a multiple of sub -> round is
        // exact; right_offset may be short on the final chunk -> ceil.
        g.lc                   = (left_offset + sub / 2) / sub;
        g.rc                   = (right_offset + sub - 1) / sub;
    }
    return true;
}

void copy_mel_window(const DiarMelView & mel, int win_lo, int win_hi, std::vector<float> & dst) {
    const int M = win_hi - win_lo;
    dst.resize(static_cast<size_t>(mel.n_mels) * M);
    if (!mel.time_major) {
        const int64_t stride = mel.n_frames - mel.base;
        for (int m = 0; m < mel.n_mels; ++m) {
            const float * src = mel.data + static_cast<size_t>(m) * stride + (win_lo - mel.base);
            std::copy(src, src + M, dst.data() + static_cast<size_t>(m) * M);
        }
        return;
    }
    for (int j = 0; j < M; ++j) {
        const float * src = mel.data + static_cast<size_t>(win_lo - mel.base + j) * mel.n_mels;
        for (int m = 0; m < mel.n_mels; ++m) {
            dst[static_cast<size_t>(m) * M + j] = src[m];
        }
    }
}

}  // namespace

void diar_stream_start(DiarStreamScratch & sc, int emb_dim) {
    sc.stream.reset(emb_dim);
    sc.chunk_stt = 0;
    sc.chunk_idx = 0;
}

int64_t diar_stream_keep_from(const DiarStreamScratch & sc, const SortformerStreamParams & P, int sub) {
    const int64_t stt = sc.chunk_stt;
    if (P.feat_first_chunk > 0) {
        return std::max<int64_t>(0, stt - P.feat_cache);
    }
    return stt - std::min<int64_t>(static_cast<int64_t>(P.chunk_left_context) * sub, stt);
}

transcribe_status diar_stream_advance(DiarStreamScratch &            sc,
                                      const SortformerHParams &      hp,
                                      const pk::ParakeetHParams &    chp,
                                      const pk::ParakeetWeights &    conformer,
                                      const SortformerWeights &      w,
                                      const char *                   backend,
                                      ggml_backend_sched_t           sched,
                                      int                            n_threads,
                                      const SortformerStreamParams & P,
                                      const DiarMelView &            mel,
                                      int64_t                        feat_len,
                                      transcribe::SessionCore *      abort_session) {
    const int ed    = chp.enc_d_model;
    const int n_spk = hp.max_speakers;
    const int sub   = hp.enc_subsampling_factor;

    if (sub <= 0 || P.chunk_len <= 0 || sched == nullptr) {
        return TRANSCRIBE_ERR_INVALID_ARG;
    }
    const bool external_cadence = P.feat_first_chunk > 0;
    if (external_cadence && (feat_len < 0 || P.chunk_left_context != 0 || P.chunk_right_context != 0)) {
        return TRANSCRIBE_ERR_INVALID_ARG;
    }

    DiarChunkGeom g;
    while (diar_next_chunk(sc, P, sub, feat_len, mel.n_frames, g)) {
        if (abort_session != nullptr && abort_session->poll_abort()) {
            return TRANSCRIBE_ERR_ABORTED;
        }
        if (g.win_lo < mel.base || g.win_hi > mel.n_frames) {
            return TRANSCRIBE_ERR_INVALID_ARG;  // internal invariant: window not held
        }
        const int M = g.win_hi - g.win_lo;

        if (sc.compute_ctx != nullptr) {
            ggml_free(sc.compute_ctx);
            sc.compute_ctx = nullptr;
        }
        {
            ggml_init_params ip{};
            ip.mem_size    = 32 * 1024 * 1024;
            ip.mem_buffer  = nullptr;
            ip.no_alloc    = true;
            sc.compute_ctx = ggml_init(ip);
            if (sc.compute_ctx == nullptr) {
                return TRANSCRIBE_ERR_OOM;
            }
        }
        ggml_context * ctx = sc.compute_ctx;
        transcribe::debug::push_name_prefix("stream.chunk");

        // ---- Graph A: pre_encode over the mel window ----
        PreEncodeBuild A = build_pre_encode_graph(ctx, chp, conformer.pre_encode, backend, M);
        if (A.graph == nullptr) {
            transcribe::debug::pop_name_prefix();
            return TRANSCRIBE_ERR_GGUF;
        }
        int T_diar = static_cast<int>(A.out->ne[1]);

        copy_mel_window(mel, g.win_lo, g.win_hi, sc.chunk_mel_buf);

        ggml_backend_sched_reset(sched);
        if (!TRANSCRIBE_ALLOC_SCHED_GRAPH(sched, A.graph, "sortformer")) {
            transcribe::debug::pop_name_prefix();
            return TRANSCRIBE_ERR_OOM;
        }
        ggml_backend_tensor_set(A.mel_in, sc.chunk_mel_buf.data(), 0, sc.chunk_mel_buf.size() * sizeof(float));
        transcribe::configure_sched_n_threads(sched, n_threads);
        if (ggml_backend_sched_graph_compute(sched, A.graph) != GGML_STATUS_SUCCESS) {
            log_msg(TRANSCRIBE_LOG_LEVEL_ERROR, "sortformer streaming: pre_encode compute failed");
            transcribe::debug::pop_name_prefix();
            return TRANSCRIBE_ERR_BACKEND;
        }
        sc.chunk_embs_host.resize(static_cast<size_t>(T_diar) * ed);
        ggml_backend_tensor_get(A.out, sc.chunk_embs_host.data(), 0, sc.chunk_embs_host.size() * sizeof(float));

        // External cadence: discard the duplicated / partially-contexted
        // pre-encode outputs (NeMo drop_extra_pre_encoded, applied right
        // after pre_encode and before the encoder).
        if (g.drop > 0) {
            if (T_diar <= g.drop) {
                // Degenerate tail chunk: nothing valid to append.
                transcribe::debug::pop_name_prefix();
                sc.chunk_stt = g.end;
                ++sc.chunk_idx;
                continue;
            }
            sc.chunk_embs_host.erase(sc.chunk_embs_host.begin(),
                                     sc.chunk_embs_host.begin() + static_cast<size_t>(g.drop) * ed);
            T_diar -= g.drop;
        }

        // ---- host concat [spkcache | fifo | chunk_embs] ----
        const int S        = sc.stream.spkcache_n;
        const int F        = sc.stream.fifo_n;
        const int T_concat = S + F + T_diar;
        sc.concat_host.resize(static_cast<size_t>(T_concat) * ed);
        std::copy(sc.stream.spkcache.begin(), sc.stream.spkcache.begin() + static_cast<size_t>(S) * ed,
                  sc.concat_host.begin());
        std::copy(sc.stream.fifo.begin(), sc.stream.fifo.begin() + static_cast<size_t>(F) * ed,
                  sc.concat_host.begin() + static_cast<size_t>(S) * ed);
        std::copy(sc.chunk_embs_host.begin(), sc.chunk_embs_host.end(),
                  sc.concat_host.begin() + static_cast<size_t>(S + F) * ed);

        // ---- Graph B: xscale + 17 blocks + proj + 18 tf + head ----
        StreamInferBuild B = build_stream_infer_graph(ctx, hp, chp, conformer, w, backend, T_concat);
        if (B.graph == nullptr) {
            transcribe::debug::pop_name_prefix();
            return TRANSCRIBE_ERR_GGUF;
        }
        fill_rel_pos_emb(sc.pos_buf, sc.pos_div_term, 2 * T_concat - 1, ed);

        ggml_backend_sched_reset(sched);
        if (!TRANSCRIBE_ALLOC_SCHED_GRAPH(sched, B.graph, "sortformer")) {
            transcribe::debug::pop_name_prefix();
            return TRANSCRIBE_ERR_OOM;
        }
        ggml_backend_tensor_set(B.concat_in, sc.concat_host.data(), 0, sc.concat_host.size() * sizeof(float));
        ggml_backend_tensor_set(B.pos_emb_in, sc.pos_buf.data(), 0, sc.pos_buf.size() * sizeof(float));
        transcribe::configure_sched_n_threads(sched, n_threads);
        if (ggml_backend_sched_graph_compute(sched, B.graph) != GGML_STATUS_SUCCESS) {
            log_msg(TRANSCRIBE_LOG_LEVEL_ERROR, "sortformer streaming: infer compute failed");
            transcribe::debug::pop_name_prefix();
            return TRANSCRIBE_ERR_BACKEND;
        }
        sc.stream_preds_host.resize(static_cast<size_t>(T_concat) * n_spk);
        ggml_backend_tensor_get(B.preds, sc.stream_preds_host.data(), 0, sc.stream_preds_host.size() * sizeof(float));

        transcribe::debug::pop_name_prefix();

        // ---- host streaming update (FIFO + AOSC compress) ----
        streaming_update_sync(sc.stream, P, n_spk, ed, sc.chunk_embs_host, T_diar, sc.stream_preds_host, T_concat, g.lc,
                              g.rc);

        sc.chunk_stt = g.end;
        ++sc.chunk_idx;
    }
    return TRANSCRIBE_OK;
}

transcribe_status run_diar_streaming_core(DiarStreamScratch &            sc,
                                          const SortformerHParams &      hp,
                                          const pk::ParakeetHParams &    chp,
                                          const pk::ParakeetWeights &    conformer,
                                          const SortformerWeights &      w,
                                          const char *                   backend,
                                          ggml_backend_sched_t           sched,
                                          int                            n_threads,
                                          const SortformerStreamParams & P,
                                          const float *                  mel_buf,
                                          int                            mel_n_mels,
                                          int                            mel_n_frames,
                                          transcribe::SessionCore *      abort_session) {
    if (hp.enc_subsampling_factor <= 0 || P.chunk_len <= 0 || sched == nullptr || mel_buf == nullptr) {
        return TRANSCRIBE_ERR_INVALID_ARG;
    }
    diar_stream_start(sc, chp.enc_d_model);
    DiarMelView mel;
    mel.data     = mel_buf;
    mel.n_mels   = mel_n_mels;
    mel.base     = 0;
    mel.n_frames = mel_n_frames;
    return diar_stream_advance(sc, hp, chp, conformer, w, backend, sched, n_threads, P, mel, mel_n_frames,
                               abort_session);
}

// Family wrapper: resolve the operating point, run the core, trim, dump,
// and hand back the frame probabilities.
static transcribe_status run_streaming(SortformerSession *          pc,
                                       SortformerModel *            pm,
                                       int                          mel_n_mels,
                                       int                          mel_n_frames,
                                       double                       ms_per_frame,
                                       transcribe_sortformer_preset preset,
                                       DiarizeProbs &               out) {
    const SortformerStreamParams P = resolve_stream_params(pm->hparams, preset);
    if (const transcribe_status st = ensure_sched(pc, pm); st != TRANSCRIBE_OK) {
        return st;
    }

    const int64_t           t_stream_start = ggml_time_us();
    const transcribe_status st = run_diar_streaming_core(pc->scratch, pm->hparams, pm->conformer_hp, pm->conformer,
                                                         pm->weights, pm->backend.c_str(), pc->sched, pc->n_threads, P,
                                                         pc->mel_buf.data(), mel_n_mels, mel_n_frames, pc);
    if (st != TRANSCRIBE_OK) {
        return st;
    }
    pc->t_encode_us = ggml_time_us() - t_stream_start;

    // Trim padding tail: NeMo total_preds[:, :ceil(feat_len/sub)].
    const int sub      = pm->hparams.enc_subsampling_factor;
    const int n_spk    = pm->hparams.max_speakers;
    const int n_frames = (mel_n_frames + sub - 1) / sub;
    const int used_n   = std::min(pc->scratch.stream.total_n, n_frames);

    if (transcribe::debug::enabled()) {
        const long long shape[2] = { used_n, n_spk };
        transcribe::debug::dump_host_f32("diar.probs", pc->scratch.stream.total_preds.data(),
                                         static_cast<long long>(used_n) * n_spk, shape, 2, "diarize");
    }

    out.probs.assign(pc->scratch.stream.total_preds.begin(),
                     pc->scratch.stream.total_preds.begin() + static_cast<size_t>(used_n) * n_spk);
    out.n_frames   = used_n;
    out.n_speakers = n_spk;
    out.frame_ms   = ms_per_frame;
    return TRANSCRIBE_OK;
}

// Mel -> (optional offline parity dump) -> streaming forward.
static transcribe_status diarize_pcm(SortformerSession *          pc,
                                     SortformerModel *            pm,
                                     const float *                pcm,
                                     int                          n_samples,
                                     transcribe_sortformer_preset preset,
                                     DiarizeProbs &               out) {
    transcribe::debug::init();

    if (!pm->mel.has_value()) {
        return TRANSCRIBE_ERR_INVALID_ARG;
    }
    int mel_n_mels = 0, mel_n_frames = 0;
    if (const transcribe_status mst =
            pm->mel->compute(pcm, static_cast<size_t>(n_samples), pc->mel_buf, mel_n_mels, mel_n_frames);
        mst != TRANSCRIBE_OK) {
        return mst;
    }

    const double ms_per_frame =
        1000.0 * static_cast<double>(pm->hparams.frame_hop) / static_cast<double>(pm->hparams.fe_sample_rate);

    // Offline forward: parity dumps only. Gated behind an explicit env
    // (set by validate.py cmd_cpp) because it runs full-context O(T^2)
    // attention over the WHOLE clip — fine for the short oracle, but it would
    // OOM on the many-minute audio the DER runner feeds (which also enables
    // dumping, to read diar.probs). The streaming path is always the product.
    if (transcribe::debug::enabled() && std::getenv("TRANSCRIBE_SORTFORMER_OFFLINE_DUMP") != nullptr) {
        if (const transcribe_status st = run_offline_forward(pc, pm, mel_n_frames); st != TRANSCRIBE_OK) {
            return st;
        }
    }

    // Streaming AOSC/FIFO forward drives the product output + diar.probs.
    return run_streaming(pc, pm, mel_n_mels, mel_n_frames, ms_per_frame, preset, out);
}

// Kind+slot probe: the operating-point preset on the DIARIZE_RUN slot.
static bool accepts_ext_kind(const transcribe_model * model, transcribe_ext_slot slot, uint32_t kind) {
    return model != nullptr && slot == TRANSCRIBE_EXT_SLOT_DIARIZE_RUN &&
           kind == TRANSCRIBE_EXT_KIND_SORTFORMER_DIARIZE;
}

// The caller's preset, read as a raw int (see transcribe::enum_field_raw):
// an out-of-range value must be rejected before it is loaded as the enum.
static int ext_preset_raw(const transcribe_diarize_params * params) {
    return transcribe::enum_field_raw(
        &reinterpret_cast<const transcribe_sortformer_diarize_ext *>(params->family)->preset);
}

static transcribe_status check_preset(int preset) {
    switch (preset) {
        case TRANSCRIBE_SORTFORMER_PRESET_DEFAULT:
        case TRANSCRIBE_SORTFORMER_PRESET_VERY_HIGH_LATENCY:
        case TRANSCRIBE_SORTFORMER_PRESET_HIGH_LATENCY:
        case TRANSCRIBE_SORTFORMER_PRESET_LOW_LATENCY:
            return TRANSCRIBE_OK;
        default:
            return TRANSCRIBE_ERR_INVALID_ARG;
    }
}

// ---- DIARIZE role ----

static int diarize_max_speakers(const transcribe_model * model) {
    return static_cast<const SortformerModel *>(model)->hparams.max_speakers;
}

static transcribe_diarize_session * diarize_new_session() {
    return new SortformerSession();
}

static transcribe_status diarize_run_validate(const transcribe_diarize_params * params) {
    if (const transcribe_status st = transcribe_ext_check(params->family, TRANSCRIBE_EXT_KIND_SORTFORMER_DIARIZE,
                                                          sizeof(struct transcribe_sortformer_diarize_ext));
        st != TRANSCRIBE_OK) {
        return st;
    }
    return check_preset(ext_preset_raw(params));
}

static transcribe_status diarize_run(transcribe_diarize_session *      session,
                                     const float *                     pcm,
                                     int                               n_samples,
                                     const transcribe_diarize_params * params,
                                     DiarizeProbs &                    out) {
    auto * pc = static_cast<SortformerSession *>(session);
    if (pc->poll_abort()) {
        return TRANSCRIBE_ERR_ABORTED;
    }
    // Range-checked by diarize_run_validate before the dispatcher got here.
    const transcribe_sortformer_preset preset = params->family != nullptr ?
                                                    static_cast<transcribe_sortformer_preset>(ext_preset_raw(params)) :
                                                    TRANSCRIBE_SORTFORMER_PRESET_DEFAULT;
    return diarize_pcm(pc, static_cast<SortformerModel *>(session->model), pcm, n_samples, preset, out);
}

// ---- DIARIZE push-audio stream ----

namespace {

double diar_frame_ms(const SortformerHParams & hp) {
    return 1000.0 * static_cast<double>(hp.frame_hop) / static_cast<double>(hp.fe_sample_rate);
}

void append_mel(SortformerPushStream & ps, const std::vector<float> & seg, int n_mels, int stride, int col0, int n) {
    const size_t old = ps.mel_tm.size();
    ps.mel_tm.resize(old + static_cast<size_t>(n) * n_mels);
    float * dst = ps.mel_tm.data() + old;
    for (int t = 0; t < n; ++t) {
        for (int m = 0; m < n_mels; ++m) {
            dst[static_cast<size_t>(t) * n_mels + m] = seg[static_cast<size_t>(m) * stride + col0 + t];
        }
    }
    ps.mel_frames += n;
}

// Append every mel frame that is final (frame t needs samples up to
// t*hop + n_fft/2). normalize=none makes frames independent, and a segment
// starting 2 hops early holds each new frame's window and pre-emphasis input,
// so this equals the whole-clip mel.
transcribe_status stream_mel(SortformerSession * pc, SortformerModel * pm, bool final_) {
    SortformerPushStream &    ps  = pc->push;
    const SortformerHParams & hp  = pm->hparams;
    const int64_t             hop = hp.fe_hop_length;
    const int64_t             n   = ps.pcm_received;

    const int64_t n_valid = n / hop;
    int64_t       b       = n_valid;
    if (!final_) {
        const int64_t half = hp.fe_n_fft / 2;
        b                  = n < half ? 0 : std::min<int64_t>(n_valid, (n - half) / hop + 1);
    }
    const int64_t a = ps.mel_frames;
    if (b > a) {
        const int64_t s0 = std::max<int64_t>(0, (a - 2) * hop);
        if (s0 < ps.pcm_tail_base) {
            return TRANSCRIBE_ERR_INVALID_ARG;  // internal invariant
        }
        const float * seg    = ps.pcm_tail.data() + (s0 - ps.pcm_tail_base);
        const size_t  nseg   = static_cast<size_t>(n - s0);
        int           n_mels = 0, n_frames = 0;
        if (const transcribe_status st = pm->mel->compute(seg, nseg, ps.seg_mel, n_mels, n_frames);
            st != TRANSCRIBE_OK) {
            return st;
        }
        append_mel(ps, ps.seg_mel, n_mels, n_frames, static_cast<int>(a - s0 / hop), static_cast<int>(b - a));
    }
    if (final_ && n % hop != 0) {
        // The trailing center-pad frame the whole-clip mel zeroes.
        ps.mel_tm.resize(ps.mel_tm.size() + static_cast<size_t>(hp.fe_num_mels), 0.0f);
        ps.mel_frames += 1;
    }
    const int64_t next_s0 = std::max<int64_t>(0, (ps.mel_frames - 2) * hop);
    if (!final_ && next_s0 > ps.pcm_tail_base) {
        ps.pcm_tail.erase(ps.pcm_tail.begin(), ps.pcm_tail.begin() + (next_s0 - ps.pcm_tail_base));
        ps.pcm_tail_base = next_s0;
    }
    return TRANSCRIBE_OK;
}

// Run the ready chunks, then drop the mel the next window no longer reaches.
transcribe_status stream_advance(SortformerSession * pc, SortformerModel * pm, int64_t feat_len) {
    SortformerPushStream & ps = pc->push;
    if (const transcribe_status st = ensure_sched(pc, pm); st != TRANSCRIBE_OK) {
        return st;
    }
    DiarMelView mel;
    mel.data       = ps.mel_tm.data();
    mel.n_mels     = pm->hparams.fe_num_mels;
    mel.base       = ps.mel_base;
    mel.n_frames   = ps.mel_frames;
    mel.time_major = true;
    if (const transcribe_status st =
            diar_stream_advance(pc->scratch, pm->hparams, pm->conformer_hp, pm->conformer, pm->weights,
                                pm->backend.c_str(), pc->sched, pc->n_threads, ps.P, mel, feat_len, pc);
        st != TRANSCRIBE_OK) {
        return st;
    }
    const int64_t keep =
        std::min(ps.mel_frames, diar_stream_keep_from(pc->scratch, ps.P, pm->hparams.enc_subsampling_factor));
    if (keep > ps.mel_base) {
        const size_t drop = static_cast<size_t>(keep - ps.mel_base) * static_cast<size_t>(mel.n_mels);
        ps.mel_tm.erase(ps.mel_tm.begin(), ps.mel_tm.begin() + static_cast<std::ptrdiff_t>(drop));
        ps.mel_base = keep;
    }
    return TRANSCRIBE_OK;
}

// New chunk frames (up to absolute frame `limit`) -> delta; not retained.
void take_delta(SortformerSession * pc, const SortformerModel * pm, int limit, DiarizeProbs & delta) {
    SortformerStreamState & st      = pc->scratch.stream;
    const int               n_spk   = pm->hparams.max_speakers;
    const int               pending = static_cast<int>(st.total_preds.size() / static_cast<size_t>(n_spk));
    const int               emitted = st.total_n - pending;
    const int               n       = std::max(0, std::min(st.total_n, limit) - emitted);
    delta.probs.assign(st.total_preds.begin(), st.total_preds.begin() + static_cast<size_t>(n) * n_spk);
    delta.n_frames   = n;
    delta.n_speakers = n_spk;
    delta.frame_ms   = diar_frame_ms(pm->hparams);
    st.total_preds.clear();
    if (transcribe::debug::enabled()) {
        pc->push.dump_probs.insert(pc->push.dump_probs.end(), delta.probs.begin(), delta.probs.end());
    }
}

}  // namespace

static transcribe_status diarize_stream_begin(transcribe_diarize_session *      session,
                                              const transcribe_diarize_params * params) {
    auto * pc = static_cast<SortformerSession *>(session);
    auto * pm = static_cast<SortformerModel *>(session->model);
    transcribe::debug::init();
    if (!pm->mel.has_value()) {
        return TRANSCRIBE_ERR_INVALID_ARG;
    }
    // Range-checked by diarize_run_validate.
    const transcribe_sortformer_preset preset = params->family != nullptr ?
                                                    static_cast<transcribe_sortformer_preset>(ext_preset_raw(params)) :
                                                    TRANSCRIBE_SORTFORMER_PRESET_DEFAULT;
    pc->push.clear();
    pc->push.P = resolve_stream_params(pm->hparams, preset);
    if (pc->push.P.chunk_len <= 0 || pc->push.P.chunk_left_context < 0 || pc->push.P.chunk_right_context < 0) {
        return TRANSCRIBE_ERR_INVALID_ARG;
    }
    diar_stream_start(pc->scratch, pm->conformer_hp.enc_d_model);
    return TRANSCRIBE_OK;
}

static transcribe_status diarize_stream_feed(transcribe_diarize_session * session,
                                             const float *                pcm,
                                             int                          n_samples,
                                             DiarizeProbs &               delta) {
    auto * pc = static_cast<SortformerSession *>(session);
    auto * pm = static_cast<SortformerModel *>(session->model);
    if (pc->poll_abort()) {
        return TRANSCRIBE_ERR_ABORTED;
    }
    SortformerPushStream & ps = pc->push;
    if (n_samples > 0) {
        ps.pcm_tail.insert(ps.pcm_tail.end(), pcm, pcm + n_samples);
        ps.pcm_received += n_samples;
    }
    const int64_t t0 = ggml_time_us();
    if (const transcribe_status st = stream_mel(pc, pm, /*final_=*/false); st != TRANSCRIBE_OK) {
        return st;
    }
    const int64_t t1 = ggml_time_us();
    if (const transcribe_status st = stream_advance(pc, pm, /*feat_len=*/-1); st != TRANSCRIBE_OK) {
        return st;
    }
    pc->t_mel_us    = t1 - t0;
    pc->t_encode_us = ggml_time_us() - t1;
    take_delta(pc, pm, pc->scratch.stream.total_n, delta);
    return TRANSCRIBE_OK;
}

static transcribe_status diarize_stream_flush(transcribe_diarize_session * session, DiarizeProbs & delta) {
    auto *                    pc = static_cast<SortformerSession *>(session);
    auto *                    pm = static_cast<SortformerModel *>(session->model);
    const SortformerHParams & hp = pm->hparams;
    if (pc->poll_abort()) {
        return TRANSCRIBE_ERR_ABORTED;
    }
    SortformerPushStream & ps       = pc->push;
    // Too short for two mel frames (run rejects it): no frames.
    const int64_t          feat_len = (ps.pcm_received + hp.fe_hop_length - 1) / hp.fe_hop_length;
    int                    limit    = 0;
    if (feat_len >= 2) {
        const int64_t t0 = ggml_time_us();
        if (const transcribe_status st = stream_mel(pc, pm, /*final_=*/true); st != TRANSCRIBE_OK) {
            return st;
        }
        if (ps.mel_frames != feat_len) {
            return TRANSCRIBE_ERR_INVALID_ARG;  // internal invariant
        }
        const int64_t t1 = ggml_time_us();
        if (const transcribe_status st = stream_advance(pc, pm, feat_len); st != TRANSCRIBE_OK) {
            return st;
        }
        pc->t_mel_us    = t1 - t0;
        pc->t_encode_us = ggml_time_us() - t1;
        // NeMo total_preds[:, :ceil(feat_len / sub)].
        const int sub   = hp.enc_subsampling_factor;
        limit           = static_cast<int>((feat_len + sub - 1) / sub);
    }
    take_delta(pc, pm, limit, delta);
    if (transcribe::debug::enabled()) {
        const long long n        = static_cast<long long>(ps.dump_probs.size() / static_cast<size_t>(hp.max_speakers));
        const long long shape[2] = { n, hp.max_speakers };
        transcribe::debug::dump_host_f32("diar.probs", ps.dump_probs.data(), n * hp.max_speakers, shape, 2, "diarize");
    }
    return TRANSCRIBE_OK;
}

static void diarize_stream_reset(transcribe_diarize_session * session) {
    auto * pc = static_cast<SortformerSession *>(session);
    pc->push.clear();
    diar_stream_start(pc->scratch, 0);
}

static const DiarizeOps k_diarize_ops = {
    /* .max_speakers = */ diarize_max_speakers,
    /* .new_session  = */ diarize_new_session,
    /* .run_validate = */ diarize_run_validate,
    /* .run          = */ diarize_run,
    /* .stream_begin = */ diarize_stream_begin,
    /* .stream_feed  = */ diarize_stream_feed,
    /* .stream_flush = */ diarize_stream_flush,
    /* .stream_reset = */ diarize_stream_reset,
};

extern const Arch arch = {
    /* .name             = */ "sortformer",
    /* .load_header      = */ load_header,
    /* .load_weights     = */ load_weights,
    /* .init_context     = */ nullptr,
    /* .run              = */ nullptr,
    /* .run_batch        = */ nullptr,
    /* .stream_validate  = */ nullptr,
    /* .stream_begin     = */ nullptr,
    /* .stream_feed      = */ nullptr,
    /* .stream_finalize  = */ nullptr,
    /* .stream_reset     = */ nullptr,
    /* .accepts_ext_kind = */ accepts_ext_kind,
    /* .run_validate     = */ nullptr,
    /* .diarize          = */ &k_diarize_ops,
};

}  // namespace transcribe::sortformer

// ---------------------------------------------------------------------------
// Public sortformer extension init function (global scope, C linkage).
// Defined here so transcribe.cpp stays family-agnostic; stamps the
// transcribe_ext header (size + kind) and the preset default.
// ---------------------------------------------------------------------------

extern "C" void transcribe_sortformer_diarize_ext_init(struct transcribe_sortformer_diarize_ext * p) {
    if (p == nullptr) {
        return;
    }
    std::memset(p, 0, sizeof(*p));
    p->ext.size = sizeof(*p);
    p->ext.kind = TRANSCRIBE_EXT_KIND_SORTFORMER_DIARIZE;
    p->preset   = TRANSCRIBE_SORTFORMER_PRESET_DEFAULT;
}
