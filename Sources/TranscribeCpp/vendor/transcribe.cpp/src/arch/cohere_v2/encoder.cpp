// arch/cohere_v2/encoder.cpp - Cohere Transcribe 2 encoder graph and
// word-timestamp heads. Each stage cites the reference
// (modeling_cohere_asr_v2.py, "M") it ports; see encoder.h for the lengths.

#include "encoder.h"

#include "conformer/conformer.h"
#include "ggml.h"
#include "transcribe-debug.h"

#include <cmath>
#include <cstdio>
#include <cstring>
#include <string>

namespace transcribe::cohere_v2 {

namespace conf = transcribe::conformer;

int subsample_stage(int l, const HParams & hp) {
    // M CohereAsrV2EncoderSubsamplingConv2D._get_output_length /
    // _get_subsampling_output_length: (l + 2p - k) // s + 1, p = (k - 1) // 2.
    const int p = (hp.sub_kernel - 1) / 2;
    const int n = l + 2 * p - hp.sub_kernel;
    // Python floor division (n may be negative for l == 0).
    const int q = n >= 0 ? n / hp.sub_stride : -((-n + hp.sub_stride - 1) / hp.sub_stride);
    return q + 1;
}

int subsample_length(int l, const HParams & hp) {
    for (int s = 0; s < hp.sub_n_stages; ++s) {
        l = subsample_stage(l, hp);
    }
    return l;
}

void rope_tables(float theta, int d, int pos0, int n_pos, std::vector<float> & cos_out, std::vector<float> & sin_out) {
    // M CohereAsrV2EncoderRotaryEmbedding.compute_default_rope_parameters /
    // forward (the decoder's CohereAsrV2RotaryEmbedding is identical):
    //   inv_freq = 1.0 / (base ** (torch.arange(0, dim, 2, dtype=float) / dim))   (f32)
    //   freqs    = position_ids.float() * inv_freq                               (f32)
    //   emb      = cat(freqs, freqs); cos = emb.cos(); sin = emb.sin()            (f32)
    // pow / cos / sin are evaluated in double and rounded once to f32 (the
    // correctly rounded f32 result, which torch's vectorized f32 kernels hit
    // to within their 1-ULP bound).
    const int          half = d / 2;
    std::vector<float> inv_freq(half);
    for (int i = 0; i < half; ++i) {
        const float e = static_cast<float>(2 * i) / static_cast<float>(d);
        const float p = static_cast<float>(std::pow(static_cast<double>(theta), static_cast<double>(e)));
        inv_freq[i]   = 1.0f / p;
    }
    cos_out.resize(static_cast<size_t>(n_pos) * d);
    sin_out.resize(static_cast<size_t>(n_pos) * d);
    for (int t = 0; t < n_pos; ++t) {
        const float pos = static_cast<float>(pos0 + t);
        float *     c   = cos_out.data() + static_cast<size_t>(t) * d;
        float *     s   = sin_out.data() + static_cast<size_t>(t) * d;
        for (int i = 0; i < half; ++i) {
            const float f  = pos * inv_freq[i];
            const float cv = static_cast<float>(std::cos(static_cast<double>(f)));
            const float sv = static_cast<float>(std::sin(static_cast<double>(f)));
            c[i]           = cv;
            c[i + half]    = cv;
            s[i]           = sv;
            s[i + half]    = sv;
        }
    }
}

namespace {

// Subsampling convs with batch N == 1.
//  - conv2d_n1: conf::conv_2d_f32 (im2col + mul_mat) without its trailing
//    permute + cont: with N == 1 the mul_mat result [OW*OH, OC] already is
//    [OW, OH, OC, 1]. Same ops on the same values: bit-identical.
//  - pointwise_n1 (GPU only; 1x1, stride 1, no padding): the 1x1 im2col is a
//    plain transpose [W, H, C] -> [C, W, H], done as one cont(permute) (ggml
//    Metal's im2col took ~16 ms on this shape on an M1). The CPU keeps the
//    im2col form.
ggml_tensor * conv2d_n1(ggml_context * ctx, ggml_tensor * a, ggml_tensor * b, int s, int p) {
    ggml_tensor * im =
        ggml_im2col(ctx, a, b, s, s, p, p, 1, 1, /*is_2D=*/true, GGML_TYPE_F32);  // [IC*KH*KW, OW, OH, 1]
    ggml_tensor * r = ggml_mul_mat(ctx, ggml_reshape_2d(ctx, im, im->ne[0], im->ne[1] * im->ne[2]),
                                   ggml_reshape_2d(ctx, a, a->ne[0] * a->ne[1] * a->ne[2], a->ne[3]));  // [OW*OH, OC]
    return ggml_reshape_4d(ctx, r, im->ne[1], im->ne[2], a->ne[3], 1);
}

ggml_tensor * pointwise_n1(ggml_context * ctx, ggml_tensor * a, ggml_tensor * b) {
    const int64_t W = b->ne[0], H = b->ne[1], C = b->ne[2];
    ggml_tensor * t = ggml_cont(ctx, ggml_permute(ctx, b, 1, 2, 0, 3));                                 // [C, W, H]
    ggml_tensor * r = ggml_mul_mat(ctx, ggml_reshape_2d(ctx, t, C, W * H),
                                   ggml_reshape_2d(ctx, a, a->ne[0] * a->ne[1] * a->ne[2], a->ne[3]));  // [W*H, OC]
    return ggml_reshape_4d(ctx, r, W, H, a->ne[3], 1);
}

// Metal: Conv1d over channel-fastest frames x [IC, L] -> [OC, L] (stride 1,
// symmetric zero padding) as K matmuls of shifted views, summed in f32. ggml
// Metal's 1-D im2col took ~4 ms per boundary-head conv on jfk (M1), and the
// channel-fastest layout drops the two transposes around it. (ggml's direct
// CONV_2D op was slower here on Metal.)
ggml_tensor * conv1d_taps(ggml_context * ctx, ggml_tensor * k, ggml_tensor * x, int pad, int dil) {
    const int64_t K = k->ne[0], IC = k->ne[1], OC = k->ne[2], L = x->ne[1];
    ggml_tensor * xp  = ggml_pad_ext(ctx, x, 0, 0, pad, pad, 0, 0, 0, 0);  // [IC, L + 2 pad]
    ggml_tensor * kt  = ggml_cont(ctx, ggml_permute(ctx, k, 2, 0, 1, 3));  // [IC, OC, K]
    ggml_tensor * acc = nullptr;
    for (int64_t j = 0; j < K; ++j) {
        // tap j: kernel[j, :, :] as [IC, OC]; frames j*dil .. j*dil + L - 1.
        ggml_tensor * wj = ggml_view_2d(ctx, kt, IC, OC, kt->nb[1], j * kt->nb[2]);
        ggml_tensor * xj = ggml_view_2d(ctx, xp, IC, L, xp->nb[1], j * dil * xp->nb[1]);
        ggml_tensor * yj = ggml_mul_mat(ctx, wj, xj);  // [OC, L]
        acc              = acc == nullptr ? yj : ggml_add(ctx, acc, yj);
    }
    return acc;
}

struct Builder {
    ggml_context *        ctx;
    const HParams &       hp;
    const EncoderConfig & cfg;
    EncoderGraph &        eg;

    bool keep(DumpLevel min_level) const { return !cfg.long_form && cfg.dump_level >= min_level; }

    ggml_tensor * dump(ggml_tensor * t, const std::string & name) {
        transcribe::debug::mark_tensor_for_dump(t);
        eg.dumps.emplace_back(name, t);
        return t;
    }

    ggml_tensor * linear(ggml_tensor * x, ggml_tensor * w, ggml_tensor * b) {
        ggml_tensor * y = ggml_mul_mat(ctx, w, x);
        if (b != nullptr) {
            y = ggml_add(ctx, y, b);
        }
        return y;
    }

    // M CohereAsrV2EncoderRMSNorm: x * rsqrt(mean(x^2) + eps) * weight, over ne0.
    ggml_tensor * rms(ggml_tensor * x, ggml_tensor * w) {
        return ggml_mul(ctx, ggml_rms_norm(ctx, x, hp.enc_rms_eps), w);
    }

    // M apply_rotary_pos_emb: x * cos + rotate_half(x) * sin, rotate_half(x) =
    // cat(-x2, x1) over the head dim. x [hd, H, T] contiguous; cos / sin
    // [hd, 1, T] broadcast over heads.
    ggml_tensor * rope(ggml_tensor * x, ggml_tensor * cos3, ggml_tensor * sin3) {
        const int64_t half = x->ne[0] / 2;
        ggml_tensor * x1   = ggml_view_3d(ctx, x, half, x->ne[1], x->ne[2], x->nb[1], x->nb[2], 0);
        ggml_tensor * x2   = ggml_view_3d(ctx, x, half, x->ne[1], x->ne[2], x->nb[1], x->nb[2], half * x->nb[0]);
        ggml_tensor * rot  = ggml_concat(ctx, ggml_neg(ctx, x2), x1, 0);
        return ggml_add(ctx, ggml_mul(ctx, x, cos3), ggml_mul(ctx, rot, sin3));
    }

    // M CohereAsrV2EncoderFeedForward: down(silu(gate(x)) * up(x)), biased.
    ggml_tensor * ffn(ggml_tensor * h,
                      ggml_tensor * gw,
                      ggml_tensor * gb,
                      ggml_tensor * uw,
                      ggml_tensor * ub,
                      ggml_tensor * dw,
                      ggml_tensor * db,
                      ggml_tensor * guw,
                      ggml_tensor * gub,
                      bool          detail,
                      const char *  prefix) {
        // Packed gate || up: one matmul + one bias add, then ggml_swiglu
        // (silu of the first half times the second half).
        ggml_tensor * sw = guw != nullptr ? ggml_swiglu(ctx, linear(h, guw, gub)) :
                                            ggml_swiglu_split(ctx, linear(h, gw, gb), linear(h, uw, ub));
        if (detail) {
            dump(sw, std::string(prefix) + ".swiglu");
        }
        ggml_tensor * out = linear(sw, dw, db);
        if (detail) {
            dump(out, std::string(prefix) + ".out");
        }
        return out;
    }

    ggml_tensor * time_mask(ggml_tensor * x, int stage) {
        ggml_tensor * m = eg.sub_masks[stage];
        return m != nullptr ? ggml_mul(ctx, x, m) : x;
    }

    void new_sub_mask(int stage, int T_stage, int valid) {
        eg.sub_valid[stage] = valid;
        if (valid >= T_stage) {
            return;
        }
        ggml_tensor * m = ggml_new_tensor_4d(ctx, GGML_TYPE_F32, 1, T_stage, 1, 1);
        char          name[48];
        std::snprintf(name, sizeof(name), "enc.sub_mask.%d", stage);
        ggml_set_name(m, name);
        ggml_set_input(m);
        eg.sub_masks[stage] = m;
    }
};

}  // namespace

EncoderGraph build_encoder_graph(ggml_context * ctx, const Weights & w, const HParams & hp, const EncoderConfig & cfg) {
    EncoderGraph eg;
    Builder      bd{ ctx, hp, cfg, eg };

    const int T_mel = cfg.n_mel_frames;
    const int L     = cfg.n_mel_valid;
    const int d     = hp.enc_d_model;
    const int nh    = hp.enc_n_heads;
    const int hd    = hp.enc_head_dim;

    eg.graph = ggml_new_graph_custom(ctx, 32768, false);

    eg.mel_in = ggml_new_tensor_2d(ctx, GGML_TYPE_F32, T_mel, hp.n_mels);
    ggml_set_name(eg.mel_in, "enc.mel.in");
    ggml_set_input(eg.mel_in);

    // ---- Subsampling (M CohereAsrV2EncoderSubsamplingConv2D.forward) ----
    // Image layout [W = freq, H = time, C, N] (torch (N, C, T, F)).
    const int pad = (hp.sub_kernel - 1) / 2;
    const int s   = hp.sub_stride;
    eg.sub_masks.assign(2 * hp.sub_n_stages, nullptr);
    eg.sub_valid.assign(2 * hp.sub_n_stages, 0);

    ggml_tensor * x = ggml_cont(ctx, ggml_transpose(ctx, eg.mel_in));  // [n_mels, T_mel]
    x               = ggml_reshape_4d(ctx, x, hp.n_mels, T_mel, 1, 1);

    int t_full  = T_mel;
    int t_valid = L;
    // conv0 -> mask -> act. Every Conv2d output is masked in time to the
    // valid length (pointwise convs keep the length), before the activation.
    x           = conv2d_n1(ctx, w.pre_encode.conv0_w, x, s, pad);
    x           = conf::add_conv_bias(ctx, x, w.pre_encode.conv0_b);
    t_full      = subsample_stage(t_full, hp);
    t_valid     = subsample_stage(t_valid, hp);
    bd.new_sub_mask(0, t_full, t_valid);
    x = bd.time_mask(x, 0);
    x = ggml_silu(ctx, x);
    for (int st = 0; st + 1 < hp.sub_n_stages; ++st) {
        // Direct depthwise op (one pass over all channels) on GPUs and, on the
        // CPU, for quantized files (CPU wall time -1..-13%, nano Q8_0 most).
        // BF16 / F16 / F32 files on the CPU keep the im2col form (the C
        // channels as C single-channel images, vec_dot over K = 9): the
        // reference-dtype parity path the tolerances are measured on; the
        // direct op rounds differently (as accurate vs a float64 evaluation,
        // but a different draw at the ill-conditioned frames).
        x       = cfg.dw_direct ? ggml_conv_2d_dw_direct(ctx, w.pre_encode.dw_w[st], x, s, s, pad, pad, 1, 1) :
                                  conf::conv_2d_dw_f32(ctx, w.pre_encode.dw_w[st], x, s, s, pad, pad, 1, 1);
        x       = conf::add_conv_bias(ctx, x, w.pre_encode.dw_b[st]);
        t_full  = subsample_stage(t_full, hp);
        t_valid = subsample_stage(t_valid, hp);
        bd.new_sub_mask(1 + 2 * st, t_full, t_valid);
        x = bd.time_mask(x, 1 + 2 * st);
        x = cfg.gpu ? pointwise_n1(ctx, w.pre_encode.pw_w[st], x) : conv2d_n1(ctx, w.pre_encode.pw_w[st], x, 1, 0);
        x = conf::add_conv_bias(ctx, x, w.pre_encode.pw_b[st]);
        bd.new_sub_mask(2 + 2 * st, t_full, t_valid);
        x = bd.time_mask(x, 2 + 2 * st);
        x = ggml_silu(ctx, x);
    }
    // Flatten like transpose(1, 2).reshape(B, T, C * F): channel-major, then
    // freq. x [F', T, C] -> [F', C, T] -> [C * F', T].
    {
        const int64_t F = x->ne[0];
        const int64_t C = x->ne[2];
        x               = ggml_cont(ctx, ggml_permute(ctx, x, 0, 2, 1, 3));
        x               = ggml_reshape_2d(ctx, x, F * C, t_full);
    }
    x = bd.linear(x, w.pre_encode.out_w, w.pre_encode.out_b);  // [d, T_full]
    if (bd.keep(DumpLevel::Light)) {
        bd.dump(x, "enc.pre_encode.out");
    }

    eg.T_full   = t_full;
    eg.T_valid  = t_valid;
    const int T = t_full;

    // ---- Masks and RoPE inputs (M CohereAsrV2Encoder.forward) ----
    eg.rope_cos = ggml_new_tensor_2d(ctx, GGML_TYPE_F32, hd, T);
    eg.rope_sin = ggml_new_tensor_2d(ctx, GGML_TYPE_F32, hd, T);
    ggml_set_name(eg.rope_cos, "enc.rope.cos");
    ggml_set_name(eg.rope_sin, "enc.rope.sin");
    ggml_set_input(eg.rope_cos);
    ggml_set_input(eg.rope_sin);
    ggml_tensor * cos3 = ggml_reshape_3d(ctx, eg.rope_cos, hd, 1, T);
    ggml_tensor * sin3 = ggml_reshape_3d(ctx, eg.rope_sin, hd, 1, T);
    if (t_valid < T) {
        // Key mask (create_bidirectional_mask over the subsampled attention
        // mask) and the conv module's frame mask.
        eg.attn_mask = ggml_new_tensor_2d(ctx, GGML_TYPE_F32, T, T);
        ggml_set_name(eg.attn_mask, "enc.attn_mask");
        ggml_set_input(eg.attn_mask);
        eg.conv_mask = ggml_new_tensor_2d(ctx, GGML_TYPE_F32, 1, T);
        ggml_set_name(eg.conv_mask, "enc.conv_mask");
        ggml_set_input(eg.conv_mask);
    }
    const float kq_scale = static_cast<float>(std::pow(static_cast<double>(hd), -0.5));

    std::vector<bool> detail(hp.enc_n_layers, false);
    for (int i : { 0, hp.ctc_layer, hp.wbh_layer, hp.enc_n_layers - 1 }) {
        detail[i] = true;
    }

    ggml_tensor * ctc_src = nullptr;
    ggml_tensor * wbh_src = nullptr;

    for (int il = 0; il < hp.enc_n_layers; ++il) {
        const EncBlock & b   = w.blocks[il];
        const bool       det = detail[il] && bd.keep(DumpLevel::Full);
        char             pfx[48];
        std::snprintf(pfx, sizeof(pfx), "enc.block.%d", il);
        const std::string P(pfx);

        // x += 0.5 * FFN1(RMSNorm(x))   (M CohereAsrV2EncoderBlock.forward)
        {
            ggml_tensor * h = bd.rms(x, b.norm_ff1_w);
            if (det) {
                bd.dump(h, P + ".ff1.norm");
            }
            ggml_tensor * f = bd.ffn(h, b.ff1_gate_w, b.ff1_gate_b, b.ff1_up_w, b.ff1_up_b, b.ff1_down_w, b.ff1_down_b,
                                     b.ff1_gu_w, b.ff1_gu_b, det, (P + ".ff1").c_str());
            x               = ggml_add(ctx, x, ggml_scale(ctx, f, hp.enc_ffn_scale));
        }

        // x += attn(RMSNorm(x))   (M CohereAsrV2EncoderAttention.forward)
        {
            ggml_tensor * h = bd.rms(x, b.norm_attn_w);
            if (det) {
                bd.dump(h, P + ".attn.norm");
            }
            ggml_tensor * q = nullptr;
            ggml_tensor * k = nullptr;
            ggml_tensor * v = nullptr;
            if (b.attn_qkv_w != nullptr) {
                // One matmul over q || k || v, then strided views per part.
                ggml_tensor * qkv = ggml_mul_mat(ctx, b.attn_qkv_w, h);  // [3d, T]
                const size_t  es  = ggml_element_size(qkv);
                q                 = ggml_view_3d(ctx, qkv, hd, nh, T, hd * es, qkv->nb[1], 0);
                k                 = ggml_view_3d(ctx, qkv, hd, nh, T, hd * es, qkv->nb[1], d * es);
                v                 = ggml_view_3d(ctx, qkv, hd, nh, T, hd * es, qkv->nb[1], 2 * d * es);
            } else {
                q = ggml_reshape_3d(ctx, ggml_mul_mat(ctx, b.attn_q_w, h), hd, nh, T);
                k = ggml_reshape_3d(ctx, ggml_mul_mat(ctx, b.attn_k_w, h), hd, nh, T);
                v = ggml_reshape_3d(ctx, ggml_mul_mat(ctx, b.attn_v_w, h), hd, nh, T);
            }
            q = bd.rope(bd.rms(q, b.attn_q_norm), cos3, sin3);
            k = bd.rope(bd.rms(k, b.attn_k_norm), cos3, sin3);

            ggml_tensor * Q  = ggml_permute(ctx, q, 0, 2, 1, 3);                  // [hd, T, H]
            ggml_tensor * K  = ggml_permute(ctx, k, 0, 2, 1, 3);                  // [hd, T, H]
            ggml_tensor * Vt = ggml_cont(ctx, ggml_permute(ctx, v, 1, 2, 0, 3));  // [T, hd, H]
            ggml_tensor * kq = ggml_mul_mat(ctx, K, Q);                           // [T_k, T_q, H]
            kq               = ggml_soft_max_ext(ctx, kq, eg.attn_mask, kq_scale, 0.0f);
            ggml_tensor * o  = ggml_mul_mat(ctx, Vt, kq);                         // [hd, T_q, H]
            o                = ggml_cont(ctx, ggml_permute(ctx, o, 0, 2, 1, 3));  // [hd, H, T]
            o                = ggml_reshape_2d(ctx, o, d, T);
            o                = bd.linear(o, b.attn_out_w, b.attn_out_b);
            if (det) {
                bd.dump(o, P + ".attn.out");
            }
            x = ggml_add(ctx, x, o);
        }

        // x += conv(RMSNorm(x))   (M CohereAsrV2EncoderConvolutionModule.forward)
        {
            ggml_tensor * h = bd.rms(x, b.norm_conv_w);
            if (det) {
                bd.dump(h, P + ".conv.norm");
            }
            ggml_tensor * c  = bd.linear(h, b.conv_pw1_w, b.conv_pw1_b);  // [2d, T]
            // GLU over channels: first half * sigmoid(second half).
            ggml_tensor * ca = ggml_view_2d(ctx, c, d, T, c->nb[1], 0);
            ggml_tensor * cb = ggml_view_2d(ctx, c, d, T, c->nb[1], static_cast<size_t>(d) * c->nb[0]);
            c                = ggml_mul(ctx, ca, ggml_sigmoid(ctx, cb));  // [d, T]
            if (eg.conv_mask != nullptr) {
                c = ggml_mul(ctx, c, eg.conv_mask);                       // masked_fill of the padding frame
            }
            // Depthwise conv1d (k, pad (k-1)/2, groups = d) as ssm_conv over the
            // time-major, zero-padded input: out[c, t] = sum_j xpad[t + j, c] * w[c, j].
            const int     kp = (hp.enc_conv_kernel - 1) / 2;
            ggml_tensor * ct = ggml_cont(ctx, ggml_transpose(ctx, c));  // [T, d]
            ct               = ggml_pad_ext(ctx, ct, kp, kp, 0, 0, 0, 0, 0, 0);
            ct               = ggml_reshape_3d(ctx, ct, T + 2 * kp, d, 1);
            ggml_tensor * y  = ggml_ssm_conv(ctx, ct, ggml_reshape_2d(ctx, b.conv_dw_w, hp.enc_conv_kernel, d));
            y                = ggml_reshape_2d(ctx, y, d, T);
            if (b.conv_dw_b != nullptr) {
                y = ggml_add(ctx, y, b.conv_dw_b);
            }
            // BatchNorm1d (eval): x * alpha + beta.
            y = ggml_add(ctx, ggml_mul(ctx, y, b.conv_bn_alpha), b.conv_bn_beta);
            y = ggml_silu(ctx, y);
            y = bd.linear(y, b.conv_pw2_w, b.conv_pw2_b);
            if (det) {
                bd.dump(y, P + ".conv.out");
            }
            x = ggml_add(ctx, x, y);
        }

        // x += 0.5 * FFN2(RMSNorm(x))
        {
            ggml_tensor * h = bd.rms(x, b.norm_ff2_w);
            if (det) {
                bd.dump(h, P + ".ff2.norm");
            }
            ggml_tensor * f = bd.ffn(h, b.ff2_gate_w, b.ff2_gate_b, b.ff2_up_w, b.ff2_up_b, b.ff2_down_w, b.ff2_down_b,
                                     b.ff2_gu_w, b.ff2_gu_b, det, (P + ".ff2").c_str());
            x               = ggml_add(ctx, x, ggml_scale(ctx, f, hp.enc_ffn_scale));
        }

        if (bd.keep(DumpLevel::Full) || (bd.keep(DumpLevel::Light) && detail[il])) {
            bd.dump(x, P + ".out");
        }
        if (il == hp.ctc_layer) {
            ctc_src = x;
        }
        if (il == hp.wbh_layer) {
            wbh_src = x;
        }
    }

    // Final RMSNorm (M CohereAsrV2Encoder.out_norm) and the decoder's
    // encoder projection (M CohereAsrV2Decoder.proj, no bias).
    ggml_tensor * fin = bd.rms(x, w.enc_final_norm);
    if (bd.keep(DumpLevel::Light) || (cfg.long_form && cfg.dump_level != DumpLevel::None)) {
        bd.dump(fin, "enc.final");
    }
    eg.enc_dec_out = ggml_mul_mat(ctx, w.enc_dec_proj, fin);  // [D, T_full]
    if (bd.keep(DumpLevel::Light)) {
        bd.dump(eg.enc_dec_out, "enc_dec_proj.out");
    }
    ggml_set_output(eg.enc_dec_out);
    ggml_build_forward_expand(eg.graph, eg.enc_dec_out);

    if (cfg.heads) {
        const bool lf_dump = cfg.long_form && cfg.dump_level != DumpLevel::None;
        // CTC head (M _word_timestamp_logits, CohereAsrV2EncoderCTCHead: a
        // kernel-1 Conv1d) on block ctc_layer's output, all T_full frames.
        eg.ctc_logits      = bd.linear(ctc_src, w.ctc_w, w.ctc_b);  // [n_classes, T_full]
        if (bd.keep(DumpLevel::Light) || lf_dump) {
            bd.dump(eg.ctc_logits, "ctc.logits");
        }
        ggml_set_output(eg.ctc_logits);
        ggml_build_forward_expand(eg.graph, eg.ctc_logits);

        // Word boundary head (M _word_boundary_logits + CohereAsrV2WordBoundaryHead):
        // block wbh_layer's output on the T_valid frames, mel on the L valid
        // frames. Layout [H, frames] (channel-fastest).
        const int     H  = hp.wbh_hidden;
        const int     S  = hp.sub_factor;
        ggml_tensor * e  = ggml_view_2d(ctx, wbh_src, d, t_valid, wbh_src->nb[1], 0);
        ggml_tensor * ep = bd.linear(e, w.wbh_enc_proj_w, w.wbh_enc_proj_b);  // [H, T_valid]
        if (bd.keep(DumpLevel::Full)) {
            bd.dump(ep, "wbh.enc_proj");
        }
        // proj[:, :, None] + subframe_embeddings -> flatten(1, 2) -> [:L]
        // (8 * T_valid >= L always, so the pad branch never applies).
        ggml_tensor * hs = ggml_repeat_4d(ctx, ggml_reshape_3d(ctx, ep, H, 1, t_valid), H, S, t_valid, 1);
        hs               = ggml_add(ctx, hs, w.wbh_subframe);
        hs               = ggml_reshape_2d(ctx, hs, H, static_cast<int64_t>(S) * t_valid);
        if (static_cast<int64_t>(S) * t_valid > L) {
            hs = ggml_view_2d(ctx, hs, H, L, hs->nb[1], 0);
        }
        // mel_projection: Conv1d(n_mels -> H, k, pad (k-1)/2) over mel[:, :L].
        ggml_tensor * mp = nullptr;
        if (cfg.metal) {
            ggml_tensor * mel_c = ggml_cont(
                ctx,
                ggml_transpose(ctx, ggml_view_2d(ctx, eg.mel_in, L, hp.n_mels, eg.mel_in->nb[1], 0)));  // [n_mels, L]
            mp = conv1d_taps(ctx, w.wbh_mel_proj_w, mel_c, (hp.wbh_mel_kernel - 1) / 2, 1);             // [H, L]
        } else {
            ggml_tensor * mel_l = ggml_cont(ctx, ggml_view_2d(ctx, eg.mel_in, L, hp.n_mels, eg.mel_in->nb[1], 0));
            mp = conf::conv_1d_f32(ctx, w.wbh_mel_proj_w, ggml_reshape_3d(ctx, mel_l, L, hp.n_mels, 1), 1,
                                   (hp.wbh_mel_kernel - 1) / 2, 1);                    // [L, H, 1]
            mp = ggml_cont(ctx, ggml_transpose(ctx, ggml_reshape_2d(ctx, mp, L, H)));  // [H, L]
        }
        mp = ggml_add(ctx, mp, w.wbh_mel_proj_b);
        if (bd.keep(DumpLevel::Full)) {
            bd.dump(mp, "wbh.mel_proj");
        }
        ggml_tensor * hx = ggml_add(ctx, hs, mp);  // [H, L]
        for (size_t j = 0; j < w.wbh_blocks.size(); ++j) {
            const BoundaryBlock & bb  = w.wbh_blocks[j];
            const int             dil = hp.wbh_dilations[j];
            // GroupNorm(1, H): normalize over all H * L values, then affine.
            // ggml_group_norm (one group spanning ne0 x ne1) accumulates the
            // mean and variance in double on every CPU build. Not ggml_norm on
            // a flattened row: under GGML_USE_ACCELERATE (Apple) that sums the
            // up to ~10^6 values with f32 vDSP_sve / vDSP_measqv, which made
            // wbh.logits 2-3x less accurate than the fp32 reference on 20-35 s
            // pieces (Stage 4 2B evidence).
            ggml_tensor *         n   = nullptr;
            if (cfg.metal) {
                // Metal: ggml's group-norm kernel reduces one group in ONE
                // threadgroup (~10 ms per call on jfk's 256 x 1100 values on
                // an M1); the same statistics from parallel row sums (f32,
                // like the kernel). Biased variance, eps inside the sqrt.
                const float   inv_n = 1.0f / (static_cast<float>(H) * static_cast<float>(L));
                ggml_tensor * mean  = ggml_sum_rows(ctx, ggml_reshape_2d(ctx, ggml_sum_rows(ctx, hx), L, 1));  // [1, 1]
                mean                = ggml_scale(ctx, mean, inv_n);
                ggml_tensor * dx    = ggml_sub(ctx, hx, mean);
                ggml_tensor * var =
                    ggml_sum_rows(ctx, ggml_reshape_2d(ctx, ggml_sum_rows(ctx, ggml_sqr(ctx, dx)), L, 1));
                var = ggml_scale_bias(ctx, var, inv_n, hp.wbh_gn_eps);
                n   = ggml_div(ctx, dx, ggml_sqrt(ctx, var));
            } else {
                n = ggml_reshape_3d(ctx, hx, H, L, 1);
                n = ggml_group_norm(ctx, n, 1, hp.wbh_gn_eps);
                n = ggml_reshape_2d(ctx, n, H, L);
            }
            n               = ggml_add(ctx, ggml_mul(ctx, n, bb.norm_w), bb.norm_b);
            // Dilated Conv1d(H -> H, k, dilation, pad dilation * (k // 2)).
            ggml_tensor * c = nullptr;
            if (cfg.metal) {
                c = conv1d_taps(ctx, bb.conv_w, n, dil * (hp.wbh_kernel / 2), dil);      // [H, L]
            } else {
                ggml_tensor * nt = ggml_cont(ctx, ggml_transpose(ctx, n));               // [L, H]
                c = conf::conv_1d_f32(ctx, bb.conv_w, ggml_reshape_3d(ctx, nt, L, H, 1), 1, dil * (hp.wbh_kernel / 2),
                                      dil);                                              // [L, H, 1]
                c = ggml_cont(ctx, ggml_transpose(ctx, ggml_reshape_2d(ctx, c, L, H)));  // [H, L]
            }
            c  = ggml_add(ctx, c, bb.conv_b);
            c  = ggml_gelu_erf(ctx, c);
            c  = bd.linear(c, bb.pw_w, bb.pw_b);
            hx = ggml_add(ctx, hx, c);
            if (bd.keep(DumpLevel::Full)) {
                bd.dump(hx, "wbh.block." + std::to_string(j) + ".out");
            }
        }
        eg.wbh_logits = bd.linear(hx, w.wbh_cls_w, w.wbh_cls_b);  // [2, L]
        if (bd.keep(DumpLevel::Light) || lf_dump) {
            bd.dump(eg.wbh_logits, "wbh.logits");
        }
        ggml_set_output(eg.wbh_logits);
        ggml_build_forward_expand(eg.graph, eg.wbh_logits);
    }

    for (auto & kv : eg.dumps) {
        ggml_build_forward_expand(eg.graph, kv.second);
    }
    return eg;
}

void fill_encoder_inputs(const EncoderGraph & eg,
                         const HParams &      hp,
                         std::vector<float> * cos_keep,
                         std::vector<float> * sin_keep) {
    for (size_t i = 0; i < eg.sub_masks.size(); ++i) {
        ggml_tensor * m = eg.sub_masks[i];
        if (m == nullptr) {
            continue;
        }
        std::vector<float> v(static_cast<size_t>(m->ne[1]), 0.0f);
        for (int t = 0; t < eg.sub_valid[i] && t < static_cast<int>(v.size()); ++t) {
            v[t] = 1.0f;
        }
        ggml_backend_tensor_set(m, v.data(), 0, v.size() * sizeof(float));
    }
    const int T = eg.T_full;
    if (eg.attn_mask != nullptr) {
        std::vector<float> v(static_cast<size_t>(T) * T, 0.0f);
        for (int q = 0; q < T; ++q) {
            for (int k = eg.T_valid; k < T; ++k) {
                v[static_cast<size_t>(q) * T + k] = -INFINITY;
            }
        }
        ggml_backend_tensor_set(eg.attn_mask, v.data(), 0, v.size() * sizeof(float));
    }
    if (eg.conv_mask != nullptr) {
        std::vector<float> v(static_cast<size_t>(T), 0.0f);
        for (int t = 0; t < eg.T_valid; ++t) {
            v[t] = 1.0f;
        }
        ggml_backend_tensor_set(eg.conv_mask, v.data(), 0, v.size() * sizeof(float));
    }
    std::vector<float> c, s;
    rope_tables(hp.enc_rope_theta, hp.enc_head_dim, 0, T, c, s);
    ggml_backend_tensor_set(eg.rope_cos, c.data(), 0, c.size() * sizeof(float));
    ggml_backend_tensor_set(eg.rope_sin, s.data(), 0, s.size() * sizeof(float));
    if (cos_keep != nullptr) {
        *cos_keep = std::move(c);
    }
    if (sin_keep != nullptr) {
        *sin_keep = std::move(s);
    }
}

}  // namespace transcribe::cohere_v2
