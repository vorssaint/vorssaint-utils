// arch/cohere_v2/decoder.cpp - Cohere Transcribe 2 decoder graphs (see
// decoder.h). Each stage cites the reference it ports (M =
// modeling_cohere_asr_v2.py).

#include "decoder.h"

#include "encoder.h"
#include "ggml-alloc.h"
#include "ggml-backend.h"
#include "ggml.h"
#include "transcribe-debug.h"
#include "transcribe-log.h"

#include <algorithm>
#include <cmath>
#include <cstdio>
#include <string>

namespace transcribe::cohere_v2 {

bool KvCache::init(ggml_backend_t backend, const HParams & hp, int n_ctx_, int T_, ggml_type type_) {
    free();
    ggml_init_params ip{};
    ip.mem_size   = 8 * ggml_tensor_overhead() + 256;
    ip.mem_buffer = nullptr;
    ip.no_alloc   = true;
    ctx           = ggml_init(ip);
    if (ctx == nullptr) {
        return false;
    }
    const int64_t hd = hp.dec_head_dim;
    const int64_t L  = hp.dec_n_layers;
    self_k           = ggml_new_tensor_4d(ctx, type_, hd, n_ctx_, hp.dec_n_kv_heads, L);
    self_v           = ggml_new_tensor_4d(ctx, type_, n_ctx_, hd, hp.dec_n_kv_heads, L);
    cross_k          = ggml_new_tensor_4d(ctx, type_, hd, T_, hp.dec_n_heads, L);
    cross_v          = ggml_new_tensor_4d(ctx, type_, T_, hd, hp.dec_n_heads, L);
    ggml_set_name(self_k, "dec.cache.self_k");
    ggml_set_name(self_v, "dec.cache.self_v");
    ggml_set_name(cross_k, "dec.cache.cross_k");
    ggml_set_name(cross_v, "dec.cache.cross_v");
    buffer = ggml_backend_alloc_ctx_tensors(ctx, backend);
    if (buffer == nullptr) {
        ggml_free(ctx);
        ctx = nullptr;
        return false;
    }
    ggml_backend_buffer_clear(buffer, 0);
    n_ctx = n_ctx_;
    T     = T_;
    type  = type_;
    return true;
}

void KvCache::free() {
    if (buffer != nullptr) {
        safe_buffer_free(buffer);
        buffer = nullptr;
    }
    if (ctx != nullptr) {
        ggml_free(ctx);
        ctx = nullptr;
    }
    self_k = self_v = cross_k = cross_v = nullptr;
    n_ctx = T = 0;
}

namespace {

ggml_tensor * rms(ggml_context * ctx, ggml_tensor * x, ggml_tensor * w, float eps) {
    // M CohereAsrV2RMSNorm.
    return ggml_mul(ctx, ggml_rms_norm(ctx, x, eps), w);
}

// See encoder.cpp Builder::rope (M apply_rotary_pos_emb, NEOX rotate_half).
ggml_tensor * rope(ggml_context * ctx, ggml_tensor * x, ggml_tensor * cos3, ggml_tensor * sin3) {
    const int64_t half = x->ne[0] / 2;
    ggml_tensor * x1   = ggml_view_3d(ctx, x, half, x->ne[1], x->ne[2], x->nb[1], x->nb[2], 0);
    ggml_tensor * x2   = ggml_view_3d(ctx, x, half, x->ne[1], x->ne[2], x->nb[1], x->nb[2], half * x->nb[0]);
    ggml_tensor * rot  = ggml_concat(ctx, ggml_neg(ctx, x2), x1, 0);
    return ggml_add(ctx, ggml_mul(ctx, x, cos3), ggml_mul(ctx, rot, sin3));
}

}  // namespace

CrossKvGraph build_cross_kv_graph(ggml_context * ctx, const Weights & w, const HParams & hp, KvCache & cache) {
    CrossKvGraph cg;
    cg.graph     = ggml_new_graph_custom(ctx, 1024, false);
    const int T  = cache.T;
    const int H  = hp.dec_n_heads;
    const int hd = hp.dec_head_dim;
    cg.enc_in    = ggml_new_tensor_2d(ctx, GGML_TYPE_F32, hp.dec_d_model, T);
    ggml_set_name(cg.enc_in, "dec.cross.enc_in");
    ggml_set_input(cg.enc_in);
    for (int l = 0; l < hp.dec_n_layers; ++l) {
        const DecBlock & b = w.dec_blocks[l];
        // M CohereAsrV2CrossAttention.forward (computed once, then cached):
        // k = k_norm(k_proj(enc)), v = v_proj(enc); no RoPE.
        ggml_tensor *    k = ggml_reshape_3d(ctx, ggml_mul_mat(ctx, b.cross_k_w, cg.enc_in), hd, H, T);
        k                  = rms(ctx, k, b.cross_k_norm, hp.dec_rms_eps);
        ggml_tensor * kdst = ggml_view_3d(ctx, cache.cross_k, hd, T, H, cache.cross_k->nb[1], cache.cross_k->nb[2],
                                          static_cast<size_t>(l) * cache.cross_k->nb[3]);
        ggml_build_forward_expand(cg.graph, ggml_cpy(ctx, ggml_permute(ctx, k, 0, 2, 1, 3), kdst));
        ggml_tensor * v    = ggml_reshape_3d(ctx, ggml_mul_mat(ctx, b.cross_v_w, cg.enc_in), hd, H, T);
        ggml_tensor * vdst = ggml_view_3d(ctx, cache.cross_v, T, hd, H, cache.cross_v->nb[1], cache.cross_v->nb[2],
                                          static_cast<size_t>(l) * cache.cross_v->nb[3]);
        ggml_build_forward_expand(cg.graph, ggml_cpy(ctx, ggml_permute(ctx, v, 1, 2, 0, 3), vdst));
    }
    return cg;
}

DecodeGraph build_decode_graph(ggml_context *                 ctx,
                               const Weights &                w,
                               const HParams &                hp,
                               const std::vector<DecStream> & streams,
                               const DecodeOptions &          opt) {
    DecodeGraph dg;
    const int   B        = static_cast<int>(streams.size());
    const int   n        = opt.n_tok;
    const int   R        = n * B;
    const int   H        = hp.dec_n_heads;
    const int   Hkv      = hp.dec_n_kv_heads;
    const int   hd       = hp.dec_head_dim;
    const float eps      = hp.dec_rms_eps;
    const float kq_scale = static_cast<float>(std::pow(static_cast<double>(hd), -0.5));

    dg.graph = ggml_new_graph_custom(ctx, 16384, false);

    auto keep = [&](ggml_tensor * t, const std::string & name) {
        transcribe::debug::mark_tensor_for_dump(t);
        dg.dumps.emplace_back(name, t);
    };
    // Activations as the src1 of a projection (see DecodeOptions::force_vec_dot).
    auto act = [&](ggml_tensor * h) -> ggml_tensor * {
        if (!opt.force_vec_dot) {
            return h;
        }
        ggml_tensor * p = ggml_pad(ctx, h, 4, 0, 0, 0);
        return ggml_view_2d(ctx, p, h->ne[0], h->ne[1], p->nb[1], 0);
    };

    dg.tokens = ggml_new_tensor_1d(ctx, GGML_TYPE_I32, R);
    ggml_set_name(dg.tokens, "dec.tokens");
    ggml_set_input(dg.tokens);
    dg.rope_cos = ggml_new_tensor_2d(ctx, GGML_TYPE_F32, hd, R);
    dg.rope_sin = ggml_new_tensor_2d(ctx, GGML_TYPE_F32, hd, R);
    ggml_set_name(dg.rope_cos, "dec.rope.cos");
    ggml_set_name(dg.rope_sin, "dec.rope.sin");
    ggml_set_input(dg.rope_cos);
    ggml_set_input(dg.rope_sin);
    ggml_tensor * cos3 = ggml_reshape_3d(ctx, dg.rope_cos, hd, 1, R);
    ggml_tensor * sin3 = ggml_reshape_3d(ctx, dg.rope_sin, hd, 1, R);
    if (n > 1) {
        dg.causal_mask = ggml_new_tensor_2d(ctx, GGML_TYPE_F32, streams[0].n_past + n, n);
        ggml_set_name(dg.causal_mask, "dec.causal_mask");
        ggml_set_input(dg.causal_mask);
    }
    if (opt.static_kv > 0) {
        dg.rope_pos = ggml_new_tensor_1d(ctx, GGML_TYPE_I32, R);
        ggml_set_input(dg.rope_pos);
        for (int s = 0; s < B; ++s) {
            ggml_tensor * ki = ggml_new_tensor_1d(ctx, GGML_TYPE_I64, 1);
            ggml_tensor * vi = ggml_new_tensor_1d(ctx, GGML_TYPE_I64, static_cast<int64_t>(hd) * Hkv);
            const int     nc = streams[s].cache->n_ctx;
            const int     wn = opt.static_window > 0 ? std::min(opt.static_window, nc) : nc;
            ggml_tensor * km = ggml_new_tensor_2d(ctx, GGML_TYPE_F32, wn, 1);
            ggml_set_input(ki);
            ggml_set_input(vi);
            ggml_set_input(km);
            dg.k_idx.push_back(ki);
            dg.v_idx.push_back(vi);
            dg.kv_mask.push_back(km);
        }
    }

    // M CohereAsrV2Decoder.forward: embed_tokens (no scale).
    ggml_tensor * x = ggml_get_rows(ctx, w.dec_embed, dg.tokens);  // [D, R]
    if (opt.dumps_decoder) {
        keep(x, "dec.token_emb");
    }

    // Per-stream attention output [H*hd, n] -> concatenated [H*hd, R].
    auto concat_streams = [&](std::vector<ggml_tensor *> & outs) -> ggml_tensor * {
        ggml_tensor * acc = outs[0];
        for (size_t i = 1; i < outs.size(); ++i) {
            acc = ggml_concat(ctx, acc, outs[i], 1);
        }
        return acc;
    };

    for (int l = 0; l < hp.dec_n_layers; ++l) {
        const DecBlock & b = w.dec_blocks[l];

        // ---- self-attention (M CohereAsrV2SelfAttention.forward) ----
        {
            ggml_tensor * h = act(rms(ctx, x, b.norm_self_w, eps));
            ggml_tensor * q = nullptr;
            ggml_tensor * k = nullptr;
            ggml_tensor * v = nullptr;
            if (b.self_qkv_w != nullptr) {
                // One matmul over q || k || v, then strided views per part.
                ggml_tensor * qkv = ggml_mul_mat(ctx, b.self_qkv_w, h);  // [(H + 2 Hkv) hd, R]
                const size_t  es  = ggml_element_size(qkv);
                const size_t  qd  = static_cast<size_t>(H) * hd;
                const size_t  kvd = static_cast<size_t>(Hkv) * hd;
                q                 = ggml_view_3d(ctx, qkv, hd, H, R, hd * es, qkv->nb[1], 0);
                k                 = ggml_view_3d(ctx, qkv, hd, Hkv, R, hd * es, qkv->nb[1], qd * es);
                v                 = ggml_view_3d(ctx, qkv, hd, Hkv, R, hd * es, qkv->nb[1], (qd + kvd) * es);
            } else {
                q = ggml_reshape_3d(ctx, ggml_mul_mat(ctx, b.self_q_w, h), hd, H, R);
                k = ggml_reshape_3d(ctx, ggml_mul_mat(ctx, b.self_k_w, h), hd, Hkv, R);
                v = ggml_reshape_3d(ctx, ggml_mul_mat(ctx, b.self_v_w, h), hd, Hkv, R);
            }
            if (opt.static_kv > 0) {
                // GPU static steps: ggml's NEOX rope (one op instead of six;
                // cos / sin from ggml's own f32 theta, not the torch-formula
                // tables, ~1e-5 rad apart at these positions).
                q = ggml_rope_ext(ctx, rms(ctx, q, b.self_q_norm, eps), dg.rope_pos, nullptr, hd, GGML_ROPE_TYPE_NEOX,
                                  0, hp.dec_rope_theta, 1.0f, 0.0f, 1.0f, 0.0f, 0.0f);
                k = ggml_rope_ext(ctx, rms(ctx, k, b.self_k_norm, eps), dg.rope_pos, nullptr, hd, GGML_ROPE_TYPE_NEOX,
                                  0, hp.dec_rope_theta, 1.0f, 0.0f, 1.0f, 0.0f, 0.0f);
            } else {
                q = rope(ctx, rms(ctx, q, b.self_q_norm, eps), cos3, sin3);
                k = rope(ctx, rms(ctx, k, b.self_k_norm, eps), cos3, sin3);
            }
            std::vector<ggml_tensor *> outs;
            outs.reserve(B);
            for (int s = 0; s < B; ++s) {
                KvCache &     c    = *streams[s].cache;
                const int     p    = streams[s].n_past;
                const size_t  loff = static_cast<size_t>(l) * c.self_k->nb[3];
                const size_t  voff = static_cast<size_t>(l) * c.self_v->nb[3];
                ggml_tensor * ks   = ggml_view_3d(ctx, k, hd, Hkv, n, k->nb[1], k->nb[2], s * n * k->nb[2]);
                ggml_tensor * vs   = ggml_view_3d(ctx, v, hd, Hkv, n, v->nb[1], v->nb[2], s * n * v->nb[2]);
                ggml_tensor * K    = nullptr;
                ggml_tensor * V    = nullptr;
                if (opt.static_kv > 0) {
                    // Write the new K row / V column at the input indices,
                    // then attend over the first W cache rows (the static
                    // window, masked beyond n_past).
                    const int     N  = c.n_ctx;
                    ggml_tensor * kl = ggml_view_3d(ctx, c.self_k, hd, N, Hkv, c.self_k->nb[1], c.self_k->nb[2], loff);
                    ggml_tensor * vl = ggml_view_2d(ctx, c.self_v, 1, static_cast<int64_t>(N) * hd * Hkv,
                                                    ggml_element_size(c.self_v), voff);
                    ggml_tensor * kw = ggml_set_rows(ctx, kl, ggml_reshape_3d(ctx, ks, hd, 1, Hkv), dg.k_idx[s]);
                    ggml_tensor * vw = ggml_set_rows(
                        ctx, vl, ggml_reshape_2d(ctx, vs, 1, static_cast<int64_t>(hd) * Hkv), dg.v_idx[s]);
                    const int W = opt.static_window > 0 ? std::min(opt.static_window, N) : N;
                    K           = W == N ? kw : ggml_view_3d(ctx, kw, hd, W, Hkv, kw->nb[1], kw->nb[2], 0);
                    V           = ggml_view_3d(ctx, vw, W, hd, Hkv, c.self_v->nb[1], c.self_v->nb[2], 0);
                } else {
                    ggml_tensor * kdst = ggml_view_3d(ctx, c.self_k, hd, n, Hkv, c.self_k->nb[1], c.self_k->nb[2],
                                                      loff + static_cast<size_t>(p) * c.self_k->nb[1]);
                    ggml_tensor * vdst = ggml_view_3d(ctx, c.self_v, n, hd, Hkv, c.self_v->nb[1], c.self_v->nb[2],
                                                      voff + static_cast<size_t>(p) * c.self_v->nb[0]);
                    ggml_build_forward_expand(dg.graph, ggml_cpy(ctx, ggml_permute(ctx, ks, 0, 2, 1, 3), kdst));
                    ggml_build_forward_expand(dg.graph, ggml_cpy(ctx, ggml_permute(ctx, vs, 1, 2, 0, 3), vdst));
                    const int n_kv = p + n;
                    K              = ggml_view_3d(ctx, c.self_k, hd, n_kv, Hkv, c.self_k->nb[1], c.self_k->nb[2], loff);
                    V              = ggml_view_3d(ctx, c.self_v, n_kv, hd, Hkv, c.self_v->nb[1], c.self_v->nb[2], voff);
                }
                ggml_tensor * qs = ggml_view_3d(ctx, q, hd, H, n, q->nb[1], q->nb[2], s * n * q->nb[2]);
                ggml_tensor * Q  = ggml_permute(ctx, qs, 0, 2, 1, 3);  // [hd, n, H]
                // GQA: mul_mat broadcasts K / V over ne2 (q head h -> kv head
                // h / (H / Hkv)), as repeat_kv.
                ggml_tensor * kq = ggml_mul_mat(ctx, K, Q);  // [n_kv, n, H]
                kq = ggml_soft_max_ext(ctx, kq, opt.static_kv > 0 ? dg.kv_mask[s] : dg.causal_mask, kq_scale, 0.0f);
                ggml_tensor * o = ggml_mul_mat(ctx, V, kq);  // [hd, n, H]
                // [hd, n, H] -> [hd, H, n]; with n == 1 the bytes already are
                // in that order (the copy would be the identity).
                o               = n == 1 ? o : ggml_cont(ctx, ggml_permute(ctx, o, 0, 2, 1, 3));
                outs.push_back(ggml_reshape_2d(ctx, o, static_cast<int64_t>(H) * hd, n));
            }
            ggml_tensor * att = act(concat_streams(outs));
            x                 = ggml_add(ctx, x, ggml_mul_mat(ctx, b.self_o_w, att));
        }

        // ---- cross-attention (M CohereAsrV2CrossAttention.forward) ----
        {
            ggml_tensor * h = act(rms(ctx, x, b.norm_cross_w, eps));
            ggml_tensor * q = ggml_reshape_3d(ctx, ggml_mul_mat(ctx, b.cross_q_w, h), hd, H, R);
            q               = rms(ctx, q, b.cross_q_norm, eps);
            std::vector<ggml_tensor *> outs;
            outs.reserve(B);
            for (int s = 0; s < B; ++s) {
                KvCache &     c  = *streams[s].cache;
                const int     T  = c.T;
                ggml_tensor * Kc = ggml_view_3d(ctx, c.cross_k, hd, T, H, c.cross_k->nb[1], c.cross_k->nb[2],
                                                static_cast<size_t>(l) * c.cross_k->nb[3]);
                ggml_tensor * Vc = ggml_view_3d(ctx, c.cross_v, T, hd, H, c.cross_v->nb[1], c.cross_v->nb[2],
                                                static_cast<size_t>(l) * c.cross_v->nb[3]);
                ggml_tensor * qs = ggml_view_3d(ctx, q, hd, H, n, q->nb[1], q->nb[2], s * n * q->nb[2]);
                ggml_tensor * Q  = ggml_permute(ctx, qs, 0, 2, 1, 3);
                ggml_tensor * kq = ggml_mul_mat(ctx, Kc, Q);                                       // [T, n, H]
                kq               = ggml_soft_max_ext(ctx, kq, nullptr, kq_scale, 0.0f);
                ggml_tensor * o  = ggml_mul_mat(ctx, Vc, kq);                                      // [hd, n, H]
                o                = n == 1 ? o : ggml_cont(ctx, ggml_permute(ctx, o, 0, 2, 1, 3));  // see self-attention
                outs.push_back(ggml_reshape_2d(ctx, o, static_cast<int64_t>(H) * hd, n));
            }
            ggml_tensor * att = act(concat_streams(outs));
            x                 = ggml_add(ctx, x, ggml_mul_mat(ctx, b.cross_o_w, att));
        }

        // ---- MLP (M CohereAsrV2DecoderMLP): down(silu(gate(x)) * up(x)) ----
        {
            ggml_tensor * h  = act(rms(ctx, x, b.norm_ff_w, eps));
            // Packed gate || up: one matmul, then ggml_swiglu (silu of the
            // first half times the second half).
            ggml_tensor * sw = b.ff_gu_w != nullptr ? ggml_swiglu(ctx, ggml_mul_mat(ctx, b.ff_gu_w, h)) :
                                                      ggml_swiglu_split(ctx, ggml_mul_mat(ctx, b.ff_gate_w, h),
                                                                        ggml_mul_mat(ctx, b.ff_up_w, h));
            if (opt.dumps_full) {
                keep(sw, "dec.block." + std::to_string(l) + ".mlp.swiglu");
            }
            x = ggml_add(ctx, x, ggml_mul_mat(ctx, b.ff_down_w, act(sw)));
        }
        if (opt.dumps_decoder) {
            keep(x, "dec.block." + std::to_string(l) + ".out");
        }
    }

    // M CohereAsrV2Decoder.norm, then the tied proj_out (no bias).
    x = rms(ctx, x, w.dec_final_norm, eps);
    if (opt.dumps_decoder) {
        keep(x, "dec.out_before_head");
    }
    dg.logits = ggml_mul_mat(ctx, w.dec_embed, act(x));  // [V, R]
    ggml_set_output(dg.logits);
    if (opt.dumps_decoder) {
        keep(dg.logits, "dec.logits_raw");
    }
    dg.argmax = ggml_argmax(ctx, dg.logits);
    ggml_set_output(dg.argmax);
    ggml_build_forward_expand(dg.graph, dg.argmax);
    for (auto & kv : dg.dumps) {
        ggml_build_forward_expand(dg.graph, kv.second);
    }
    return dg;
}

void fill_decode_inputs(const DecodeGraph &            dg,
                        const HParams &                hp,
                        const std::vector<DecStream> & streams,
                        int                            n_tok,
                        const std::vector<int32_t> &   tokens) {
    const int B  = static_cast<int>(streams.size());
    const int hd = hp.dec_head_dim;
    ggml_backend_tensor_set(dg.tokens, tokens.data(), 0, tokens.size() * sizeof(int32_t));
    std::vector<float> cs(static_cast<size_t>(hd) * n_tok * B), sn(cs.size());
    std::vector<float> c1, s1;
    for (int s = 0; s < B; ++s) {
        rope_tables(hp.dec_rope_theta, hd, streams[s].n_past, n_tok, c1, s1);
        std::copy(c1.begin(), c1.end(), cs.begin() + static_cast<size_t>(s) * n_tok * hd);
        std::copy(s1.begin(), s1.end(), sn.begin() + static_cast<size_t>(s) * n_tok * hd);
    }
    ggml_backend_tensor_set(dg.rope_cos, cs.data(), 0, cs.size() * sizeof(float));
    ggml_backend_tensor_set(dg.rope_sin, sn.data(), 0, sn.size() * sizeof(float));
    if (dg.causal_mask != nullptr) {
        const int          p    = streams[0].n_past;
        const int          n_kv = p + n_tok;
        std::vector<float> m(static_cast<size_t>(n_kv) * n_tok);
        for (int q = 0; q < n_tok; ++q) {
            for (int k = 0; k < n_kv; ++k) {
                m[static_cast<size_t>(q) * n_kv + k] = (k <= p + q) ? 0.0f : -INFINITY;
            }
        }
        ggml_backend_tensor_set(dg.causal_mask, m.data(), 0, m.size() * sizeof(float));
    }
}

void fill_static_step_inputs(const DecodeGraph &            dg,
                             const HParams &                hp,
                             const std::vector<DecStream> & streams,
                             const std::vector<int32_t> &   tokens) {
    const int            B   = static_cast<int>(streams.size());
    const int            hd  = hp.dec_head_dim;
    const int            Hkv = hp.dec_n_kv_heads;
    std::vector<int32_t> pos(B);
    for (int s = 0; s < B; ++s) {
        pos[s] = streams[s].n_past;
    }
    ggml_backend_tensor_set(dg.tokens, tokens.data(), 0, tokens.size() * sizeof(int32_t));
    ggml_backend_tensor_set(dg.rope_pos, pos.data(), 0, pos.size() * sizeof(int32_t));
    std::vector<int64_t> vi(static_cast<size_t>(hd) * Hkv);
    for (int s = 0; s < B; ++s) {
        const int     p = streams[s].n_past;
        const int     N = streams[s].cache->n_ctx;
        const int64_t k = p;
        ggml_backend_tensor_set(dg.k_idx[s], &k, 0, sizeof(k));
        // self_v [n_ctx, hd, Hkv]: element (p, j) at p + n_ctx * j.
        for (size_t j = 0; j < vi.size(); ++j) {
            vi[j] = p + static_cast<int64_t>(N) * static_cast<int64_t>(j);
        }
        ggml_backend_tensor_set(dg.v_idx[s], vi.data(), 0, vi.size() * sizeof(int64_t));
        const int          W = static_cast<int>(dg.kv_mask[s]->ne[0]);  // the static window
        std::vector<float> m(static_cast<size_t>(W));
        for (int i = 0; i < W; ++i) {
            m[static_cast<size_t>(i)] = (i <= p) ? 0.0f : -INFINITY;
        }
        ggml_backend_tensor_set(dg.kv_mask[s], m.data(), 0, m.size() * sizeof(float));
    }
}

}  // namespace transcribe::cohere_v2
