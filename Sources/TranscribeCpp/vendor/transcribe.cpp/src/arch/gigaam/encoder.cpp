// arch/gigaam/encoder.cpp - GigaAM Conformer encoder graph builder.
//
// Reuses transcribe::conformer helpers (macaron FF, conv module, LayerNorm)
// plus gigaam-specific pieces: a 2-conv1d pre_encode and rotary self-attention
// with PRE-projection rotation (rotation applied to x before Wq/Wk; Wv gets
// unrotated x). Activations stay [d_model, T_enc, B]; T_enc = floor((T_mel-1)/4).

#include "encoder.h"

#include "conformer/conformer.h"
#include "ggml-backend.h"
#include "ggml.h"
#include "transcribe-debug.h"
#include "transcribe-log.h"
#include "weights.h"

#include <cmath>
#include <cstdio>
#include <cstdlib>
#include <vector>

namespace transcribe::gigaam {

namespace {

namespace conf = transcribe::conformer;

// Project a GigaamBlock onto the shared BlockView so we can reuse
// conf::conv_module. The attention-half fields stay nullptr because we
// run a custom rotary path; the conv module fields are the only ones
// `conf::conv_module` reads.
conf::BlockView to_conv_view(const GigaamBlock & b) {
    conf::BlockView v;
    v.conv_pw1_w = b.conv_pw1_w;
    v.conv_pw1_b = b.conv_pw1_b;
    v.conv_dw_w  = b.conv_dw_w;
    v.conv_dw_b  = b.conv_dw_b;
    v.conv_pw2_w = b.conv_pw2_w;
    v.conv_pw2_b = b.conv_pw2_b;
    v.conv_ln_w  = b.conv_ln_w;
    v.conv_ln_b  = b.conv_ln_b;
    return v;
}

// Per-stage masked-subsampling handles for variable-length offline batching.
// Each is a graph input ne=[T_stage, 1, B] (broadcast over the channel axis)
// holding 1.0 on real time frames and 0.0 on padded; the driver fills them
// from each utterance's downsampled length. Null disables the masked path
// (single-shot / same-length batches stay bit-identical to the pre-batch
// graph). See build_pre_encode for why padding must be zeroed after each relu.
struct PreEncodeMasks {
    ggml_tensor * mask_s1 = nullptr;  // after conv0 relu
    ggml_tensor * mask_s2 = nullptr;  // after conv2 relu
};

// Build the 2-conv1d pre-encode stack.
//   Input  mel_in:  ne=[T_mel, n_mels, B]  (B == 1 single-shot)
//   Output pre_enc: ne=[d_model, T_enc, B] with T_enc ≈ T_mel / 4
//
// masks (optional): variable-length batching zero-pads each utterance's mel to
// T_max along time. The convs carry bias + ReLU, so a padded zero becomes
// non-zero after the first conv and then leaks into each utterance's last VALID
// frame via the next stride-2 conv's receptive field. NeMo's masked-subsampling
// fix is to zero each conv intermediate's padded time region after every ReLU
// (mask_s1 after conv0, mask_s2 after conv2).
ggml_tensor * build_pre_encode(ggml_context *          ctx,
                               const GigaamPreEncode & pe,
                               ggml_tensor *           mel_in,
                               int                     subs_kernel_size,
                               const char *            name_prefix,
                               const PreEncodeMasks *  masks = nullptr) {
    const int padding = (subs_kernel_size - 1) / 2;  // sym pad, e.g. k=5 -> 2

    // Conv 0: in=feat_in, out=d_model. Output ne=[T_out, d_model, B].
    ggml_tensor * x = conf::conv_1d_f32(ctx, pe.conv0_w, mel_in,
                                        /*stride=*/2, padding, /*dilation=*/1);
    {
        // Bias on the OC axis (ne[1]); broadcasts over time + batch.
        ggml_tensor * bias_r = ggml_reshape_3d(ctx, pe.conv0_b, 1, x->ne[1], 1);
        x                    = ggml_add(ctx, x, bias_r);
    }
    x = ggml_relu(ctx, x);
    if (masks != nullptr && masks->mask_s1 != nullptr) {
        // mask ne=[T_out, 1, B] zeros padded time, broadcasting over OC.
        x = ggml_mul(ctx, x, masks->mask_s1);
    }

    // Conv 2: in=d_model, out=d_model. x already ne=[T_out, d_model, B].
    x = conf::conv_1d_f32(ctx, pe.conv2_w, x,
                          /*stride=*/2, padding, /*dilation=*/1);
    {
        ggml_tensor * bias_r = ggml_reshape_3d(ctx, pe.conv2_b, 1, x->ne[1], 1);
        x                    = ggml_add(ctx, x, bias_r);
    }
    x = ggml_relu(ctx, x);
    if (masks != nullptr && masks->mask_s2 != nullptr) {
        x = ggml_mul(ctx, x, masks->mask_s2);
    }

    // Transpose into the [d_model, T_enc, B] layout the conformer blocks
    // consume. The cont after permute is what does the actual byte transpose.
    x = ggml_cont(ctx, ggml_permute(ctx, x, 1, 0, 2, 3));
    (void) name_prefix;
    return x;
}

// Build the rotary attention sub-block.
//
// GigaAM applies rotary to the PRE-projection x: reshape x to
// [d_k, n_head, T, B], rotate the d_k axis with NEOX split-halves, then
// reshape back to [d_model, T, B] and apply Wq / Wk. Wv uses the
// UNROTATED x. Output projection at the end.
//
// Input  x:       [d_model, T, B]   (B == 1 single-shot)
// Output:        [d_model, T, B]
//
// attn_pad_mask (optional): variable-length key-padding mask
// ne=[T, 1, 1, B], 0 on real keys / -INF on padded. When non-null the manual
// SDPA path is forced (the mask is added onto the score matrix before
// softmax) so a real query never attends another utterance's padded tail.
ggml_tensor * build_rotary_attn(ggml_context *      ctx,
                                ggml_tensor *       x,
                                ggml_tensor *       positions,
                                const GigaamBlock & b,
                                int                 d_model,
                                int                 n_head,
                                bool                use_flash,
                                ggml_tensor *       attn_pad_mask = nullptr) {
    const int     head_dim = d_model / n_head;
    const float   scale    = 1.0f / std::sqrt(static_cast<float>(head_dim));
    const int64_t T        = x->ne[1];
    const int64_t Bb       = x->ne[2];

    // A per-utterance key-padding mask is content/length dependent, so route
    // it through the manual mul_mat + soft_max path (flash's additive mask is
    // not exercised here for a per-batch ne[3]). Same-length batches and
    // single-shot keep flash.
    const bool flash = use_flash && (attn_pad_mask == nullptr);

    // Apply rotary to x BEFORE Wq/Wk projection. The rotation operates
    // on ne[0] (which must be the head_dim axis), so reshape x to
    // [head_dim, n_head, T, B] first. NEOX mode = split-halves, matching
    // gigaam's `rtt_half(x) = [-x[..., d_k/2:], x[..., :d_k/2]]`. RoPE uses
    // ne[2] as the position axis (== T) and ne[3] as the batch (== B).
    ggml_tensor * x_rot = ggml_reshape_4d(ctx, x, head_dim, n_head, T, Bb);
    // GigaAM passes pos_emb_max_len (default 5000) as the rotary `base`
    // (theta), NOT the standard 10000: the dumped enc.pos_emb tensor matches
    // base=5000 to ~1e-6 and base=10000 is off by ~0.1.
    x_rot               = ggml_rope_ext(ctx, x_rot, positions, /*c=*/nullptr,
                                        /*n_dims=*/head_dim, GGML_ROPE_TYPE_NEOX,
                                        /*n_ctx_orig=*/0,
                                        /*theta=*/5000.0f,
                                        /*freq_scale=*/1.0f,
                                        /*ext_factor=*/0.0f,
                                        /*attn_factor=*/1.0f,
                                        /*beta_fast=*/32.0f,
                                        /*beta_slow=*/1.0f);
    // Fold heads back to [d_model, T, B] for the Wq/Wk projection.
    x_rot               = ggml_cont(ctx, ggml_reshape_3d(ctx, x_rot, d_model, T, Bb));

    // Wq, Wk on the rotated input; Wv on the original x. mul_mat broadcasts
    // the weight across the batch axis (ne[2]); outputs stay [d_model, T, B].
    ggml_tensor * q = ggml_mul_mat(ctx, b.attn_q_w, x_rot);
    if (b.attn_q_b != nullptr) {
        q = ggml_add(ctx, q, b.attn_q_b);
    }
    ggml_tensor * k = ggml_mul_mat(ctx, b.attn_k_w, x_rot);
    if (b.attn_k_b != nullptr) {
        k = ggml_add(ctx, k, b.attn_k_b);
    }
    ggml_tensor * v = ggml_mul_mat(ctx, b.attn_v_w, x);
    if (b.attn_v_b != nullptr) {
        v = ggml_add(ctx, v, b.attn_v_b);
    }

    // Reshape for SDPA. Target layout: [head_dim, T, n_head, B]. The head
    // split lands n_head at ne[1] and the utterance batch at ne[3], so the
    // attention matmuls batch over (head, utterance) cleanly.
    auto to_attn = [&](ggml_tensor * t) -> ggml_tensor * {
        // t: [d_model, T, B] -> [head_dim, n_head, T, B] -> [head_dim, T, n_head, B]
        t = ggml_reshape_4d(ctx, t, head_dim, n_head, T, Bb);
        t = ggml_permute(ctx, t, 0, 2, 1, 3);
        return ggml_cont(ctx, t);
    };
    q = to_attn(q);
    k = to_attn(k);
    v = to_attn(v);

    ggml_tensor * o;
    if (flash) {
        // Flash attention already writes contiguous
        // [head_dim, n_head, T, B] data.
        o = ggml_flash_attn_ext(ctx, q, k, v, /*mask=*/nullptr, scale, 0.0f, 0.0f);
    } else {
        ggml_tensor * kq = ggml_mul_mat(ctx, k, q);  // [T_k, T_q, n_head, B]
        // Additive key-padding mask: ne=[T_k, 1, 1, B] broadcasts over
        // queries (ne[1]) and heads (ne[2]). -INF/0 are scale-invariant, so
        // adding before soft_max_ext's internal scale is correct.
        if (attn_pad_mask != nullptr) {
            kq = ggml_add(ctx, kq, attn_pad_mask);
        }
        ggml_tensor * kq_soft = ggml_soft_max_ext(ctx, kq, /*mask=*/nullptr, scale, 0.0f);
        ggml_tensor * v_t     = ggml_cont(ctx, ggml_permute(ctx, v, 1, 0, 2, 3));
        o                     = ggml_mul_mat(ctx, v_t, kq_soft);
        // Manual attention writes [head_dim, T, n_head, B]. Transpose it
        // to the contiguous layout returned by flash attention.
        o                     = ggml_cont(ctx, ggml_permute(ctx, o, 0, 2, 1, 3));
    }
    // Fold [head_dim, n_head] into d_model without another copy.
    o = ggml_reshape_3d(ctx, o, d_model, T, Bb);

    // Output projection.
    o = ggml_mul_mat(ctx, b.attn_out_w, o);
    if (b.attn_out_b != nullptr) {
        o = ggml_add(ctx, o, b.attn_out_b);
    }
    return o;
}

// Build one Conformer block with rotary attention. Returns the
// post-norm-out tensor (= the block output).
ggml_tensor * build_block(ggml_context *           ctx,
                          ggml_tensor *            x,
                          ggml_tensor *            positions,
                          const GigaamBlock &      b,
                          int                      d_model,
                          int                      n_head,
                          int                      conv_kernel,
                          bool                     use_flash,
                          const conf::ConvPolicy & policy,
                          ggml_tensor *            attn_pad_mask  = nullptr,
                          ggml_tensor *            conv_pad_mask  = nullptr,
                          ggml_tensor **           out_after_attn = nullptr,
                          ggml_tensor **           out_after_conv = nullptr) {
    // Macaron FF1: x + 0.5 * FF(LN(x)).
    x = conf::macaron_ff_residual(ctx, x, b.norm_ff1_w, b.norm_ff1_b, b.ff1_lin1_w, b.ff1_lin1_b, b.ff1_lin2_w,
                                  b.ff1_lin2_b);

    // Self-attention residual: x + attn(LN(x)).
    {
        ggml_tensor * y = conf::layer_norm(ctx, x, b.norm_attn_w, b.norm_attn_b);
        y               = build_rotary_attn(ctx, y, positions, b, d_model, n_head, use_flash, attn_pad_mask);
        x               = ggml_add(ctx, x, y);
    }
    if (out_after_attn != nullptr) {
        *out_after_attn = x;
    }

    // Conv module residual: x + conv(LN(x)).
    {
        ggml_tensor *     y  = conf::layer_norm(ctx, x, b.norm_conv_w, b.norm_conv_b);
        conf::BlockView   cv = to_conv_view(b);
        conf::BlockParams cp{};
        cp.d_model        = d_model;
        cp.n_head         = n_head;
        cp.conv_kernel    = conv_kernel;
        cp.kv_type        = GGML_TYPE_F32;
        cp.use_flash      = use_flash;
        cp.policy         = policy;
        cp.conv_norm_type = conf::BlockParams::ConvNormType::LayerNorm;
        cp.conv_pad_mask  = conv_pad_mask;
        y                 = conf::conv_module(ctx, y, cv, cp);
        x                 = ggml_add(ctx, x, y);
    }
    if (out_after_conv != nullptr) {
        *out_after_conv = x;
    }

    // Macaron FF2.
    x = conf::macaron_ff_residual(ctx, x, b.norm_ff2_w, b.norm_ff2_b, b.ff2_lin1_w, b.ff2_lin1_b, b.ff2_lin2_w,
                                  b.ff2_lin2_b);

    // Final per-block LayerNorm. NOTE: the reference returns norm_out(x)
    // (not the residual stream); the block output IS the post-LN value.
    x = conf::layer_norm(ctx, x, b.norm_out_w, b.norm_out_b);
    return x;
}

// ---------------------------------------------------------------------------
// Zapformer encoder (GigaAM-v4, offline full-context)
// ---------------------------------------------------------------------------

constexpr float kZapRmsNormEps = 1e-6f;

ggml_tensor * zap_rms_norm(ggml_context * ctx, ggml_tensor * x, ggml_tensor * w) {
    return ggml_mul(ctx, ggml_rms_norm(ctx, x, kZapRmsNormEps), w);
}

// Multilingual-v2 uses SwishR except in ConvNeXt, which uses SwishL.
ggml_tensor * zap_activation(ggml_context * ctx, ggml_tensor * x, bool swish, bool left = false) {
    if (!swish) {
        return ggml_silu(ctx, x);
    }
    const float   scale  = left ? 0.639521598815918f : 0.683202862739563f;
    const float   shift  = left ? -2.087040662765503f : -0.31602001190185547f;
    const float   slope  = left ? -0.021007252857089043f : -0.012898006476461887f;
    const float   offset = left ? 0.2303316444158554f : 0.133248575988922f;
    ggml_tensor * y      = ggml_silu(ctx, ggml_scale_bias(ctx, x, scale, shift));
    y                    = ggml_add(ctx, y, ggml_scale(ctx, x, slope));
    return ggml_scale_bias(ctx, y, 1.0f, offset);
}

ggml_tensor * zap_feed_forward(ggml_context * ctx,
                               ggml_tensor *  x,
                               ggml_tensor *  in_w,
                               ggml_tensor *  in_b,
                               ggml_tensor *  out_w,
                               ggml_tensor *  out_b,
                               bool           swish) {
    ggml_tensor * y = ggml_add(ctx, ggml_mul_mat(ctx, in_w, x), in_b);
    return ggml_add(ctx, ggml_mul_mat(ctx, out_w, zap_activation(ctx, y, swish)), out_b);
}

ggml_tensor * zap_causal_time_pad(ggml_context * ctx, ggml_tensor * x, int64_t pad_top) {
    ggml_tensor * z =
        ggml_fill(ctx, ggml_new_tensor_4d(ctx, GGML_TYPE_F32, x->ne[0], pad_top, x->ne[2], x->ne[3]), 0.0f);
    return ggml_concat(ctx, z, x, /*dim=*/1);
}

// Frontend 2D conv. The direct CONV_2D op skips im2col's KW*KH-fold copy of the
// activation and the transpose back from the matmul layout; on Metal (M1) the
// frontend drops from ~20 ms to ~7 ms for 11 s of audio (CPU: neutral).
// Quantized kernels (direct CONV_2D takes F32/F16 only) and backends that
// prefer im2col (conf::detect_direct_pw) keep im2col.
ggml_tensor *
zap_conv_2d(ggml_context * ctx, ggml_tensor * w, ggml_tensor * x, int s0, int s1, int p0, int p1, bool direct) {
    if (direct && (w->type == GGML_TYPE_F32 || w->type == GGML_TYPE_F16)) {
        return ggml_conv_2d_direct(ctx, w, x, s0, s1, p0, p1, 1, 1);
    }
    return conf::conv_2d_f32(ctx, w, x, s0, s1, p0, p1, 1, 1);
}

// ZapformerFrontend: mel_in [T_mel, F=64, 1] -> [d_model, T_enc, 1].
ggml_tensor * build_zapformer_frontend(ggml_context *                   ctx,
                                       const ZapformerFrontendWeights & fe,
                                       ggml_tensor *                    mel_in,
                                       bool                             causal,
                                       bool                             direct_conv,
                                       bool                             swish) {
    const int64_t T_mel = mel_in->ne[0];
    const int64_t F     = mel_in->ne[1];
    const int64_t B     = mel_in->ne[2];

    // Transpose [T_mel, F, B] -> [W=F, H=T_mel, C=1, B].
    ggml_tensor * x = ggml_cont(ctx, ggml_permute(ctx, mel_in, 1, 0, 2, 3));
    x               = ggml_reshape_4d(ctx, x, F, T_mel, 1, B);

    // Conv1: stride=1, causal pad (W:1,1; H:2,0) or symmetric (1,1). Stays on
    // im2col: Metal's direct CONV_2D stages operands in half, and on the raw
    // log-mel input that triples the frontend drift (enc.subsample.out mean
    // abs 9e-5 -> 3e-4 vs the F32 reference) for ~3 ms.
    if (causal) {
        x = zap_causal_time_pad(ctx, x, 2);
        x = conf::conv_2d_f32(ctx, fe.conv0_w, x, /*s0=*/1, /*s1=*/1, /*p0=*/1, /*p1=*/0, 1, 1);
    } else {
        x = conf::conv_2d_f32(ctx, fe.conv0_w, x, 1, 1, 1, 1, 1, 1);
    }
    x = zap_activation(ctx, conf::add_conv_bias(ctx, x, fe.conv0_b), swish);

    // Conv2: stride=2, pad=(pH=1, pW=0) -> p0=0 (W/freq), p1=1 (H/time).
    x = zap_conv_2d(ctx, fe.conv1_w, x, /*s0=*/2, /*s1=*/2, /*p0=*/0, /*p1=*/1, direct_conv);
    x = zap_activation(ctx, conf::add_conv_bias(ctx, x, fe.conv1_b), swish);

    // Conv3: stride=2, pad=(pH=1, pW=0).
    x = zap_conv_2d(ctx, fe.conv2_w, x, /*s0=*/2, /*s1=*/2, /*p0=*/0, /*p1=*/1, direct_conv);
    x = zap_activation(ctx, conf::add_conv_bias(ctx, x, fe.conv2_b), swish);

    // ZapformerConvNeXt: residual + pw2(activation(pw1(dw(x)))).
    {
        ggml_tensor * res = x;
        ggml_tensor * y   = x;
        if (causal) {
            y = zap_causal_time_pad(ctx, y, 2);
            y = conf::conv_2d_dw_direct_f32(ctx, fe.cn_dw_w, y, 1, 1, /*p0=*/1, /*p1=*/0, 1, 1);
        } else {
            y = conf::conv_2d_dw_direct_f32(ctx, fe.cn_dw_w, y, 1, 1, 3, 3, 1, 1);
        }
        y = conf::add_conv_bias(ctx, y, fe.cn_dw_b);
        y = zap_conv_2d(ctx, fe.cn_pw1_w, y, 1, 1, 0, 0, direct_conv);
        y = zap_activation(ctx, conf::add_conv_bias(ctx, y, fe.cn_pw1_b), swish, /*left=*/true);
        y = zap_conv_2d(ctx, fe.cn_pw2_w, y, 1, 1, 0, 0, direct_conv);
        y = conf::add_conv_bias(ctx, y, fe.cn_pw2_b);
        x = ggml_add(ctx, res, y);
    }

    // Flatten [W, T_enc, C, B] -> [W, C, T_enc, B] -> [C*W, T_enc, B].
    x = ggml_cont(ctx, ggml_permute(ctx, x, 0, 2, 1, 3));
    x = ggml_reshape_3d(ctx, x, x->ne[0] * x->ne[1], x->ne[2], x->ne[3]);

    // Output linear -> [d_model, T_enc, B].
    x = ggml_add(ctx, ggml_mul_mat(ctx, fe.out_w, x), fe.out_b);
    return x;
}

ggml_tensor * build_zapformer_attn(ggml_context *                ctx,
                                   ggml_tensor *                 x_qk,
                                   ggml_tensor *                 x_vg,
                                   ggml_tensor *                 rope,
                                   const ZapformerLayerWeights & lw,
                                   const ZapformerStageHParams & shp,
                                   bool                          use_flash,
                                   ggml_tensor *                 attn_mask,
                                   ggml_tensor *                 attn_mask_f16) {
    const int     H     = shp.n_heads;
    const int     qdim  = shp.qdim;
    const int     vdim  = shp.vdim;
    const int64_t dq    = H * qdim;
    const int64_t dv    = H * vdim;
    const int64_t T_s   = x_qk->ne[1];
    const int64_t B     = x_qk->ne[2];
    const float   scale = 1.0f / std::sqrt(static_cast<float>(qdim));

    ggml_tensor * qk_norm = zap_rms_norm(ctx, x_qk, lw.attn_in_norm_w);
    ggml_tensor * qk      = ggml_add(ctx, ggml_mul_mat(ctx, lw.attn_qk_in_w, qk_norm), lw.attn_qk_in_b);

    // RoPE on q and k together, by the reference's F16 tables: the qk rows
    // hold 2H heads of qdim lanes (q heads, then k heads), and one batched
    // mul_mat applies rotation t (block-diagonal over adjacent lane pairs,
    // see fill_zapformer_rope_tables) to the 2H heads of frame t, so each
    // output lane is the two-product sum apply_rope computes. F32 src1
    // precision keeps backends that stage mul_mat operands in half (Metal)
    // from rounding q and k. ggml_rope_ext computes F32 tables, which moved
    // enc.out by ~6e-4.
    GGML_ASSERT(B == 1);
    ggml_tensor * qk_rot = ggml_mul_mat(ctx, rope, ggml_reshape_3d(ctx, qk, qdim, 2 * H, T_s));
    ggml_prec_set_src(qk_rot, GGML_PREC_F32, 1);

    // q and k are strided [qdim, H, T_s, 1] views into the rotated qk.
    ggml_tensor * q = ggml_view_4d(ctx, qk_rot, qdim, H, T_s, 1, qk_rot->nb[1], qk_rot->nb[2], qk_rot->nb[2] * T_s, 0);
    ggml_tensor * k = ggml_view_4d(ctx, qk_rot, qdim, H, T_s, 1, qk_rot->nb[1], qk_rot->nb[2], qk_rot->nb[2] * T_s,
                                   static_cast<size_t>(dq) * ggml_element_size(qk_rot));

    // v, gate_in and gate_out are row-strided views into vg; the gating ops
    // read them in place.
    ggml_tensor * vg    = ggml_add(ctx, ggml_mul_mat(ctx, lw.attn_vg_in_w, x_vg), lw.attn_vg_in_b);
    ggml_tensor * v_raw = ggml_view_3d(ctx, vg, dv, T_s, B, vg->nb[1], vg->nb[2], 0);
    ggml_tensor * g_in  = ggml_view_3d(ctx, vg, dv, T_s, B, vg->nb[1], vg->nb[2], dv * vg->nb[0]);
    ggml_tensor * g_out = ggml_view_3d(ctx, vg, dv, T_s, B, vg->nb[1], vg->nb[2], 2 * dv * vg->nb[0]);

    ggml_tensor * v = ggml_mul(ctx, v_raw, ggml_sigmoid(ctx, g_in));
    v               = ggml_reshape_4d(ctx, v, vdim, H, T_s, B);

    // Flash attention reads permuted q/k/v views directly and takes the
    // odd-length key mask as an F16 [T_s, T_s] input.
    const bool    flash = use_flash && (attn_mask == nullptr || attn_mask_f16 != nullptr) && (qdim == vdim);
    ggml_tensor * o     = nullptr;
    if (flash) {
        q = ggml_permute(ctx, q, 0, 2, 1, 3);
        k = ggml_permute(ctx, k, 0, 2, 1, 3);
        v = ggml_permute(ctx, v, 0, 2, 1, 3);
        o = ggml_flash_attn_ext(ctx, q, k, v, attn_mask != nullptr ? attn_mask_f16 : nullptr, scale, 0.0f, 0.0f);
    } else {
        // Permute to [head_dim, T_s, H, B] for SDPA.
        q                = ggml_cont(ctx, ggml_permute(ctx, q, 0, 2, 1, 3));
        k                = ggml_cont(ctx, ggml_permute(ctx, k, 0, 2, 1, 3));
        v                = ggml_cont(ctx, ggml_permute(ctx, v, 0, 2, 1, 3));
        ggml_tensor * kq = ggml_mul_mat(ctx, k, q);  // [T_s, T_s, H, B]
        if (attn_mask != nullptr) {
            kq = ggml_add(ctx, kq, attn_mask);
        }
        ggml_tensor * probs = ggml_soft_max_ext(ctx, kq, nullptr, scale, 0.0f);
        ggml_tensor * v_t   = ggml_cont(ctx, ggml_permute(ctx, v, 1, 0, 2, 3));
        o                   = ggml_mul_mat(ctx, v_t, probs);
        o                   = ggml_cont(ctx, ggml_permute(ctx, o, 0, 2, 1, 3));
    }

    o = ggml_reshape_3d(ctx, o, dv, T_s, B);
    o = ggml_mul(ctx, o, ggml_sigmoid(ctx, g_out));
    o = ggml_add(ctx, ggml_mul_mat(ctx, lw.attn_out_w, o), lw.attn_out_b);
    return o;
}

ggml_tensor * build_zapformer_conv(ggml_context *                ctx,
                                   ggml_tensor *                 x,
                                   const ZapformerLayerWeights & lw,
                                   int                           kernel,
                                   ggml_tensor *                 valid_mask,
                                   int64_t                       T_valid,
                                   bool                          swish) {
    const int64_t D   = x->ne[0];
    const int64_t T_s = x->ne[1];
    const int64_t B   = x->ne[2];

    ggml_tensor * cg   = ggml_add(ctx, ggml_mul_mat(ctx, lw.conv_in_w, x), lw.conv_in_b);
    ggml_tensor * cx   = ggml_view_3d(ctx, cg, D, T_s, B, cg->nb[1], cg->nb[2], 0);
    ggml_tensor * gate = ggml_view_3d(ctx, cg, D, T_s, B, cg->nb[1], cg->nb[2], D * cg->nb[0]);

    // The mask multiply already writes a contiguous [D, T_s, B] copy.
    cx = (valid_mask != nullptr) ? ggml_mul(ctx, cx, valid_mask) : ggml_cont(ctx, cx);

    // Everything below stays in the channel-innermost [D, T_s, B] layout: no
    // transposes and no im2col.
    // Global mean over valid frames: average over all T_s frames (padded
    // frames are zero) rescaled by T_s / T_valid.
    const float   t_valid = static_cast<float>(T_valid > 0 ? T_valid : 1);
    ggml_tensor * mean    = ggml_pool_2d(ctx, ggml_reshape_4d(ctx, cx, D, T_s, B, 1), GGML_OP_POOL_AVG, 1,
                                         static_cast<int>(T_s), 1, static_cast<int>(T_s), 0, 0);
    mean                  = ggml_scale(ctx, mean, static_cast<float>(T_s) / t_valid);
    mean                  = ggml_reshape_3d(ctx, mean, D, 1, B);
    mean                  = ggml_mul(ctx, mean, lw.conv_weighted_mean_w);

    // Depthwise 1D conv with symmetric padding (kernel-1)/2, as a direct
    // depthwise 2D conv on the channel-contiguous (CWHN) layout: the input is
    // [D, T_s] viewed as W=T_s, H=1, C=D and the output keeps that layout. The
    // CPU CWHN kernel also wants the [K, D] weight channel-innermost; the
    // transpose is a [K, D] copy (tiny).
    ggml_tensor * knl = lw.conv_dw_w;
    if (knl->type != GGML_TYPE_F32) {
        knl = ggml_cast(ctx, knl, GGML_TYPE_F32);
    }
    knl              = ggml_cont(ctx, ggml_transpose(ctx, ggml_reshape_2d(ctx, knl, kernel, D)));  // ne [D, K]
    knl              = ggml_permute(ctx, ggml_reshape_4d(ctx, knl, D, 1, 1, kernel), 3, 1, 2, 0);  // ne [K, 1, 1, D]
    ggml_tensor * xw = ggml_permute(ctx, ggml_reshape_4d(ctx, cx, D, T_s, 1, B), 2, 0, 1, 3);      // ne [T_s, 1, D, B]
    ggml_tensor * yw = ggml_conv_2d_dw_direct(ctx, knl, xw, /*s0=*/1, /*s1=*/1, /*p0=*/(kernel - 1) / 2, /*p1=*/0,
                                              /*d0=*/1, /*d1=*/1);
    ggml_tensor * y  = ggml_reshape_3d(ctx, ggml_permute(ctx, yw, 1, 2, 0, 3), D, T_s, B);
    y                = ggml_add(ctx, y, lw.conv_dw_b);

    // ActivationAndLinear: linear(activation((y + mean) * sigmoid(gate))).
    y = ggml_add(ctx, y, mean);
    y = ggml_mul(ctx, y, ggml_sigmoid(ctx, gate));
    y = zap_activation(ctx, y, swish);
    y = ggml_add(ctx, ggml_mul_mat(ctx, lw.conv_out_w, y), lw.conv_out_b);
    return y;
}

ggml_tensor * build_zapformer_layer(ggml_context *                ctx,
                                    ggml_tensor *                 x,
                                    ggml_tensor *                 rope,
                                    const ZapformerLayerWeights & lw,
                                    const ZapformerStageHParams & shp,
                                    bool                          use_flash,
                                    ggml_tensor *                 valid_mask,
                                    ggml_tensor *                 attn_mask,
                                    ggml_tensor *                 attn_mask_f16,
                                    int64_t                       T_valid,
                                    bool                          swish) {
    ggml_tensor * residual = x;
    ggml_tensor * qk       = x;

    x = ggml_add(ctx, x, zap_feed_forward(ctx, x, lw.ff1_in_w, lw.ff1_in_b, lw.ff1_out_w, lw.ff1_out_b, swish));
    x = ggml_add(ctx, x, build_zapformer_attn(ctx, qk, x, rope, lw, shp, use_flash, attn_mask, attn_mask_f16));
    if (shp.conv_kernel > 0) {
        x = ggml_add(ctx, x, build_zapformer_conv(ctx, x, lw, shp.conv_kernel, valid_mask, T_valid, swish));
        x = ggml_add(ctx, x, zap_feed_forward(ctx, x, lw.ff2_in_w, lw.ff2_in_b, lw.ff2_out_w, lw.ff2_out_b, swish));
    }

    ggml_tensor * blended = ggml_add(ctx, residual, ggml_scale(ctx, ggml_sub(ctx, x, residual), 0.25f));
    return zap_rms_norm(ctx, blended, lw.out_norm_w);
}

EncoderBuild build_zapformer_encoder_graph(ggml_context *        ctx,
                                           const GigaamWeights & w,
                                           const GigaamHParams & hp,
                                           int                   n_mel_frames,
                                           const char *          backend_name) {
    EncoderBuild eb{};
    eb.mel_in = ggml_new_tensor_3d(ctx, GGML_TYPE_F32, n_mel_frames, hp.fe_num_mels, 1);
    if (eb.mel_in == nullptr) {
        return eb;
    }
    ggml_set_name(eb.mel_in, "mel.in");
    ggml_set_input(eb.mel_in);

    ggml_tensor * x = build_zapformer_frontend(ctx, w.zapformer.frontend, eb.mel_in, hp.zap_causal_frontend,
                                               conf::detect_direct_pw(backend_name), hp.zap_swish);
    ggml_set_name(x, "enc.subsample.out");
    eb.dumps.pre_encode_out = x;
    transcribe::debug::mark_tensor_for_dump(x);

    const int64_t d_model = x->ne[0];
    const int64_t T_orig  = x->ne[1];
    eb.zap_T_orig         = static_cast<int>(T_orig);

    const int     max_ds = hp.zap_max_downsampling;
    const int64_t pad_t  = (T_orig % max_ds == 0) ? 0 : (max_ds - (T_orig % max_ds));
    const int64_t T_pad  = T_orig + pad_t;

    if (pad_t > 0) {
        ggml_tensor * pad = ggml_fill(ctx, ggml_new_tensor_3d(ctx, GGML_TYPE_F32, d_model, pad_t, 1), 0.0f);
        x                 = ggml_concat(ctx, x, pad, /*dim=*/1);

        eb.zap_valid_mask_in = ggml_new_tensor_3d(ctx, GGML_TYPE_F32, 1, T_pad, 1);
        eb.zap_attn_mask_in  = ggml_new_tensor_4d(ctx, GGML_TYPE_F32, T_pad, 1, 1, 1);
        ggml_set_name(eb.zap_valid_mask_in, "zap.valid_mask");
        ggml_set_name(eb.zap_attn_mask_in, "zap.attn_mask");
        ggml_set_input(eb.zap_valid_mask_in);
        ggml_set_input(eb.zap_attn_mask_in);
    }

    // RoPE rotations [qdim, qdim, T_pad], filled by fill_zapformer_rope_tables.
    // Every stage rotates positions 0..T_s-1, a prefix of them; the loader
    // requires one qdim for all stages.
    const int64_t rope_qdim = hp.zap_stages.front().qdim;
    eb.zap_rope_in          = ggml_new_tensor_3d(ctx, GGML_TYPE_F32, rope_qdim, rope_qdim, T_pad);
    ggml_set_name(eb.zap_rope_in, "zap.rope");
    ggml_set_input(eb.zap_rope_in);

    const auto &  zap      = w.zapformer;
    ggml_tensor * language = nullptr;
    if (zap.language_embed != nullptr) {
        eb.zap_language_in = ggml_new_tensor_1d(ctx, GGML_TYPE_I32, 1);
        ggml_set_name(eb.zap_language_in, "zap.language_slot");
        ggml_set_input(eb.zap_language_in);
        language = ggml_get_rows(ctx, zap.language_embed, eb.zap_language_in);
    }

    const bool use_flash = (backend_name != nullptr && std::string(backend_name).find("CPU") == std::string::npos);

    // Flash attention takes the odd-length key mask as F16 [T_pad, T_pad];
    // build it once and share it across the full-rate stages.
    ggml_tensor * attn_mask_f16 = nullptr;
    if (use_flash && eb.zap_attn_mask_in != nullptr) {
        attn_mask_f16 = ggml_cast(ctx, ggml_repeat_4d(ctx, eb.zap_attn_mask_in, T_pad, T_pad, 1, 1), GGML_TYPE_F16);
    }

    for (size_t s = 0; s < hp.zap_stages.size(); ++s) {
        const auto &  shp = hp.zap_stages[s];
        const auto &  sw  = w.zapformer.stages[s];
        const int64_t ds  = shp.downsampling;
        const int64_t T_s = T_pad / ds;

        if (ds > 1 && eb.zap_valid_mask_in != nullptr) {
            x = ggml_mul(ctx, x, eb.zap_valid_mask_in);
        }
        if (ds > 1) {
            x = ggml_reshape_3d(ctx, x, d_model * ds, T_s, 1);
        }

        ggml_tensor * rope_s      = ggml_view_3d(ctx, eb.zap_rope_in, rope_qdim, rope_qdim, T_s, eb.zap_rope_in->nb[1],
                                                 eb.zap_rope_in->nb[2], 0);
        ggml_tensor * valid_s     = (ds == 1) ? eb.zap_valid_mask_in : nullptr;
        ggml_tensor * attn_mask_s = (ds == 1) ? eb.zap_attn_mask_in : nullptr;
        ggml_tensor * attn_f16_s  = (ds == 1) ? attn_mask_f16 : nullptr;
        const int64_t T_valid_s   = (ds == 1) ? T_orig : T_s;

        ggml_tensor * stack_res = x;
        x                       = ggml_mul_mat(ctx, sw.proj_w, x);
        ggml_tensor * bypass    = ggml_scale(ctx, x, shp.residual_scales[0]);
        x                       = ggml_scale(ctx, x, shp.input_scale);

        for (int l = 0; l < shp.n_layers; ++l) {
            const auto & lw = sw.layers[l];
            x = build_zapformer_layer(ctx, x, rope_s, lw, shp, use_flash, valid_s, attn_mask_s, attn_f16_s, T_valid_s,
                                      hp.zap_swish);
            if (lw.film_w != nullptr) {
                // Apply FiLM to both the next layer input and the stage bypass.
                ggml_tensor * film  = ggml_add(ctx, ggml_mul_mat(ctx, lw.film_w, language), lw.film_b);
                ggml_tensor * gamma = ggml_view_1d(ctx, film, shp.dim, 0);
                ggml_tensor * beta  = ggml_view_1d(ctx, film, shp.dim, shp.dim * film->nb[0]);
                gamma               = ggml_scale_bias(ctx, gamma, 1.0f, 1.0f);
                x                   = ggml_add(ctx, ggml_mul(ctx, x, gamma), beta);
            }
            bypass = ggml_add(ctx, bypass, ggml_scale(ctx, x, shp.residual_scales[l + 1]));
        }

        x = ggml_add(ctx, stack_res, ggml_mul_mat(ctx, sw.proj_out_w, bypass));
        {
            char nm[32];
            std::snprintf(nm, sizeof(nm), "enc.stage.%zu.out", s);
            ggml_set_name(x, nm);
            eb.dumps.zap_stage_outs.push_back(x);
            transcribe::debug::mark_tensor_for_dump(x);
        }
        if (ds > 1) {
            x = ggml_reshape_3d(ctx, x, d_model, T_pad, 1);
        }
    }

    if (pad_t > 0) {
        x = ggml_cont(ctx, ggml_view_3d(ctx, x, d_model, T_orig, 1, x->nb[1], x->nb[2], 0));
    }

    // Final RmsNorm: x * (scale / sqrt(mean(x^2) + eps^2)).
    x = ggml_rms_norm(ctx, x, hp.zap_out_norm_eps * hp.zap_out_norm_eps);
    x = ggml_scale(ctx, x, hp.zap_out_norm_scale);

    if (language != nullptr) {
        ggml_tensor * bias = ggml_add(ctx, ggml_mul_mat(ctx, zap.fusion_lang_w, language), zap.fusion_in_b);
        ggml_tensor * y    = ggml_add(ctx, ggml_mul_mat(ctx, zap.fusion_in_w, x), bias);
        y                  = ggml_add(ctx, ggml_mul_mat(ctx, zap.fusion_out_w, ggml_relu(ctx, y)), zap.fusion_out_b);
        x                  = ggml_add(ctx, x, y);
    }

    ggml_set_name(x, "rnnt.encoded");
    ggml_set_output(x);
    eb.dumps.rnnt_encoded = x;
    eb.out                = x;

    if (transcribe::debug::enabled()) {
        ggml_tensor * enc_out_t = ggml_cont(ctx, ggml_permute(ctx, x, 1, 0, 2, 3));
        ggml_set_name(enc_out_t, "enc.out");
        eb.out             = enc_out_t;
        eb.dumps.final_out = enc_out_t;
        transcribe::debug::mark_tensor_for_dump(enc_out_t);
    }

    eb.graph = ggml_new_graph_custom(ctx, /*size=*/8192, /*grads=*/false);
    ggml_build_forward_expand(eb.graph, eb.out);
    return eb;
}

}  // namespace

// One stride-2 conv with symmetric (k-1)/2 padding: floor((in-1)/2)+1.
// GigaAM's k=5/pad=2 and parakeet's k=3/pad=1 both reduce to this.
static int pre_encode_t_out(int in) {
    return (in - 1) / 2 + 1;
}

EncoderBuild build_encoder_graph(ggml_context *        ctx,
                                 const GigaamWeights & w,
                                 const GigaamHParams & hp,
                                 int                   n_mel_frames,
                                 ggml_type /*kv_type*/,
                                 const char * backend_name,
                                 int          n_batch,
                                 bool         batch_var_len) {
    EncoderBuild eb{};
    if (ctx == nullptr || n_mel_frames <= 0) {
        log_msg(TRANSCRIBE_LOG_LEVEL_ERROR,
                "gigaam encoder: invalid arg "
                "(ctx=%p, n_mel_frames=%d)",
                static_cast<void *>(ctx), n_mel_frames);
        return eb;
    }
    if (hp.encoder_kind == EncoderKind::Zapformer) {
        if (n_batch > 1) {
            log_msg(TRANSCRIBE_LOG_LEVEL_ERROR,
                    "gigaam encoder: the Zapformer graph encodes one utterance (n_batch=%d); "
                    "batches go through run_batch_per_utterance",
                    n_batch);
            return eb;
        }
        return build_zapformer_encoder_graph(ctx, w, hp, n_mel_frames, backend_name);
    }

    if (n_batch < 1) {
        n_batch = 1;
    }
    const bool var_len_masks = batch_var_len && n_batch > 1;

    // Mel input handle. ne=[T_mel, n_mels, n_batch] (n_batch == 1 keeps the
    // pre-batch 2-D layout — ggml treats a trailing ne==1 axis identically).
    eb.mel_in = ggml_new_tensor_3d(ctx, GGML_TYPE_F32, n_mel_frames, hp.fe_num_mels, n_batch);
    if (eb.mel_in == nullptr) {
        log_msg(TRANSCRIBE_LOG_LEVEL_ERROR, "gigaam encoder: failed to allocate mel_in tensor");
        return eb;
    }
    ggml_set_name(eb.mel_in, "mel.in");
    ggml_set_input(eb.mel_in);

    // Variable-length masked-subsampling inputs (one per conv-relu stage).
    PreEncodeMasks pe_masks{};
    if (var_len_masks) {
        const int T_s1           = pre_encode_t_out(n_mel_frames);
        const int T_s2           = pre_encode_t_out(T_s1);
        eb.pre_encode_mask_s1_in = ggml_new_tensor_3d(ctx, GGML_TYPE_F32, T_s1, 1, n_batch);
        eb.pre_encode_mask_s2_in = ggml_new_tensor_3d(ctx, GGML_TYPE_F32, T_s2, 1, n_batch);
        ggml_set_name(eb.pre_encode_mask_s1_in, "enc.pre_encode.mask_s1");
        ggml_set_name(eb.pre_encode_mask_s2_in, "enc.pre_encode.mask_s2");
        ggml_set_input(eb.pre_encode_mask_s1_in);
        ggml_set_input(eb.pre_encode_mask_s2_in);
        pe_masks.mask_s1 = eb.pre_encode_mask_s1_in;
        pe_masks.mask_s2 = eb.pre_encode_mask_s2_in;
    }

    // Pre-encode: 2 stride-2 conv1d.
    ggml_tensor * x = build_pre_encode(ctx, w.pre_encode, eb.mel_in, hp.enc_subs_kernel_size, "enc.pre_encode",
                                       var_len_masks ? &pe_masks : nullptr);
    if (x == nullptr) {
        return eb;
    }
    ggml_set_name(x, "enc.subsample.out");
    eb.dumps.pre_encode_out = x;
    transcribe::debug::mark_tensor_for_dump(x);

    if (w.blocks.empty()) {
        eb.out             = x;
        eb.dumps.final_out = x;
        eb.graph           = ggml_new_graph(ctx);
        ggml_build_forward_expand(eb.graph, x);
        return eb;
    }

    const int64_t T_enc = x->ne[1];

    // Variable-length per-utterance block masks (filled host-side by the
    // driver). attn_pad_mask zeros softmax over padded keys; conv_pad_mask
    // zeros padded frames before each depthwise conv.
    if (var_len_masks) {
        eb.attn_pad_mask_in = ggml_new_tensor_4d(ctx, GGML_TYPE_F32, T_enc, 1, 1, n_batch);
        eb.conv_pad_mask_in = ggml_new_tensor_4d(ctx, GGML_TYPE_F32, T_enc, 1, n_batch, 1);
        ggml_set_name(eb.attn_pad_mask_in, "enc.attn_pad_mask");
        ggml_set_name(eb.conv_pad_mask_in, "enc.conv_pad_mask");
        ggml_set_input(eb.attn_pad_mask_in);
        ggml_set_input(eb.conv_pad_mask_in);
    }

    // Positions tensor for rotary. Allocate here, fill via
    // ggml_backend_tensor_set after compute alloc.
    ggml_tensor * positions = ggml_new_tensor_1d(ctx, GGML_TYPE_I32, T_enc);
    ggml_set_name(positions, "enc.positions");
    ggml_set_input(positions);
    eb.dumps.pos_emb = positions;

    // Conv policy. GigaAM's depthwise k=5 — Metal direct path works.
    conf::ConvPolicy policy{};
    policy.direct_pw               = conf::detect_direct_pw(backend_name);
    policy.direct_dw_in_block      = true;
    policy.direct_dw_in_pre_encode = false;
    policy.causal_pre_encode       = false;

    // Use flash attention on GPU backends; manual path on CPU.
    const bool use_flash = (backend_name != nullptr && std::string(backend_name).find("CPU") == std::string::npos);

    const int n_layers = hp.enc_n_layers;
    eb.dumps.all_block_outs.reserve(n_layers);
    eb.dumps.mid_block_idx  = n_layers / 2 - 1;
    eb.dumps.last_block_idx = n_layers - 1;

    for (int i = 0; i < n_layers; ++i) {
        x = build_block(ctx, x, positions, w.blocks[i], hp.enc_d_model, hp.enc_n_heads, hp.enc_conv_kernel, use_flash,
                        policy, eb.attn_pad_mask_in, eb.conv_pad_mask_in,
                        i == 0 ? &eb.dumps.block0_after_attn : nullptr, i == 0 ? &eb.dumps.block0_after_conv : nullptr);

        eb.dumps.all_block_outs.push_back(x);

        if (i == 0) {
            ggml_set_name(x, "enc.block.0.out");
            eb.dumps.block0_out = x;
            transcribe::debug::mark_tensor_for_dump(x);
        }
        if (i == eb.dumps.mid_block_idx) {
            char nm[32];
            std::snprintf(nm, sizeof(nm), "enc.block.%d.out", i);
            ggml_set_name(x, nm);
            eb.dumps.mid_block_out = x;
            transcribe::debug::mark_tensor_for_dump(x);
        }
        if (i == eb.dumps.last_block_idx) {
            char nm[32];
            std::snprintf(nm, sizeof(nm), "enc.block.%d.out", i);
            ggml_set_name(x, nm);
            eb.dumps.last_block_out = x;
            transcribe::debug::mark_tensor_for_dump(x);
        }
    }

    // x has ne=[d_model, T_enc, 1] = PyTorch [B, T, D]. The RNN-T / CTC
    // decoder consumes this layout directly (matches the reference's
    // `encoded.transpose(1, 2)` for the joint network). Expose it
    // before the final transpose.
    // The driver reads it back after compute, so it must be a graph output.
    ggml_set_name(x, "rnnt.encoded");
    ggml_set_output(x);
    eb.dumps.rnnt_encoded = x;
    eb.out                = x;

    // The reference ConformerEncoder.forward returns
    // `audio_signal.transpose(1, 2)` — [B, T, D] -> [B, D, T]. The
    // transposed copy only feeds the enc.out parity dump, so build it only
    // when dumps are on.
    // CRITICAL: do NOT wrap in a reshape view afterwards; ggml_set_output
    // on a view doesn't preserve the materialized cont buffer.
    if (transcribe::debug::enabled()) {
        ggml_tensor * enc_out_t = ggml_cont(ctx, ggml_permute(ctx, x, 1, 0, 2, 3));
        ggml_set_name(enc_out_t, "enc.out");
        eb.out             = enc_out_t;
        eb.dumps.final_out = enc_out_t;
        transcribe::debug::mark_tensor_for_dump(enc_out_t);
    }

    eb.graph = ggml_new_graph_custom(ctx, /*size=*/8192, /*grads=*/false);
    ggml_build_forward_expand(eb.graph, eb.out);
    return eb;
}

void fill_zapformer_rope_tables(const EncoderBuild & eb, const GigaamHParams & hp) {
    if (eb.zap_rope_in == nullptr) {
        return;
    }
    const int64_t      qdim  = eb.zap_rope_in->ne[0];
    const int64_t      half  = qdim / 2;
    const int64_t      T     = eb.zap_rope_in->ne[2];
    const int64_t      per_t = qdim * qdim;
    std::vector<float> rot(static_cast<size_t>(per_t * T), 0.0f);
    // RoPETable in modeling_gigaam.py, in F32, then rounded through F16 as the
    // checkpoint stores it. Up to position 824 this equals the checkpoint's
    // tables bit for bit (two later entries differ by one F16 ulp); a window
    // encodes at most k_window_frames positions.
    for (int64_t i = 0; i < half; ++i) {
        const float inv_freq =
            1.0f / std::pow(hp.zap_rope_base, static_cast<float>(2 * i) / static_cast<float>(2 * half));
        for (int64_t t = 0; t < T; ++t) {
            const float angle                 = static_cast<float>(t) * inv_freq;
            const float c                     = ggml_fp16_to_fp32(ggml_fp32_to_fp16(std::cos(angle)));
            const float s                     = ggml_fp16_to_fp32(ggml_fp32_to_fp16(std::sin(angle)));
            // Element (k, j) of rotation t, at k + qdim * j, weighs input lane
            // k in output lane j: y[2i] = x[2i] c - x[2i+1] s and
            // y[2i+1] = x[2i] s + x[2i+1] c, as apply_rope computes them.
            float *     r                     = rot.data() + t * per_t;
            r[2 * i + qdim * (2 * i)]         = c;
            r[2 * i + 1 + qdim * (2 * i)]     = -s;
            r[2 * i + qdim * (2 * i + 1)]     = s;
            r[2 * i + 1 + qdim * (2 * i + 1)] = c;
        }
    }
    ggml_backend_tensor_set(eb.zap_rope_in, rot.data(), 0, rot.size() * sizeof(float));
}

}  // namespace transcribe::gigaam
