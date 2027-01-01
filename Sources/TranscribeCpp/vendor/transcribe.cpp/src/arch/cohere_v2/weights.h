// arch/cohere_v2/weights.h - Cohere Transcribe 2 hyperparameters and
// weight slots.
//
// INTERNAL to src/arch/cohere_v2/. Every dimension, epsilon and prompt /
// chunker / timestamp constant comes from the GGUF KV `stt.cohere_v2.*`
// (scripts/convert-cohere_v2.py documents each key and tensor); nothing is
// hard-coded to one model size, so the nano (768 x 24 encoder) and the 2B
// (1280 x 48) share this code.
//
// Tensor layout: ggml ne order (fast-to-slow) is the reverse of the torch
// shape the converter names, e.g. a Linear torch [out, in] is ne [in, out].

#pragma once

#include "transcribe.h"

#include <cstdint>
#include <string>
#include <vector>

struct gguf_context;
struct ggml_context;
struct ggml_tensor;

namespace transcribe::cohere_v2 {

struct HParams {
    // ---- Encoder (Conformer, RMSNorm, RoPE, SwiGLU) ----
    int32_t enc_n_layers      = 0;
    int32_t enc_d_model       = 0;
    int32_t enc_n_heads       = 0;
    int32_t enc_head_dim      = 0;
    int32_t enc_d_ff          = 0;
    bool    enc_mlp_bias      = true;
    float   enc_ffn_scale     = 0.5f;  // macaron residual scale
    float   enc_rms_eps       = 0.0f;  // the f32 the reference computes with
    bool    enc_attn_out_bias = true;
    float   enc_rope_theta    = 0.0f;
    int32_t enc_max_pos       = 0;  // trained RoPE span (soft limit)
    int32_t enc_conv_kernel   = 0;
    bool    enc_conv_bias     = true;
    float   enc_bn_eps        = 0.0f;
    int32_t sub_factor        = 0;
    int32_t sub_channels      = 0;
    int32_t sub_kernel        = 0;
    int32_t sub_stride        = 0;
    int32_t sub_n_stages      = 0;  // log_stride(sub_factor)
    int32_t n_mels            = 0;

    // ---- Decoder (pre-RMSNorm transformer, GQA, RoPE) ----
    int32_t dec_n_layers   = 0;
    int32_t dec_d_model    = 0;
    int32_t dec_n_heads    = 0;
    int32_t dec_n_kv_heads = 0;
    int32_t dec_head_dim   = 0;
    int32_t dec_d_ff       = 0;
    float   dec_rms_eps    = 0.0f;
    float   dec_rope_theta = 0.0f;
    int32_t dec_max_pos    = 0;
    int32_t vocab_size     = 0;

    // ---- Decoding ----
    int32_t decoder_start_token_id = 0;
    int32_t gen_max_length         = 0;  // generation_config.max_length, prompt included
    int32_t eos_id                 = -1;
    int32_t bos_id                 = -1;
    int32_t pad_id                 = -1;
    int32_t unk_id                 = 0;

    // ---- Prompt: prefix + [style id] + [language id] ----
    std::vector<int32_t>     prompt_prefix_ids;
    std::vector<std::string> prompt_languages;
    std::vector<int32_t>     prompt_language_ids;
    int32_t                  prompt_auto_language_id = 0;
    std::vector<std::string> prompt_styles;
    std::vector<int32_t>     prompt_style_ids;
    std::string              prompt_default_style;
    std::vector<std::string> no_space_languages;

    // ---- Long-form chunker (feature extractor) ----
    float   chunk_max_audio_clip_s = 0.0f;
    float   chunk_overlap_s        = 0.0f;
    int32_t chunk_energy_window    = 0;

    // ---- Word timestamps ----
    int32_t              ctc_layer     = 0;
    int32_t              ctc_n_classes = 0;
    int32_t              ctc_blank_id  = 0;
    int32_t              wbh_layer     = 0;
    int32_t              wbh_hidden    = 0;
    int32_t              wbh_kernel    = 0;
    std::vector<int32_t> wbh_dilations;
    int32_t              wbh_mel_kernel   = 0;
    float                wbh_gn_eps       = 0.0f;
    int32_t              ts_sub_factor    = 0;
    int32_t              ts_window_frames = 0;
    double               ts_penalty       = 0.0;  // the processor's Python float (see weights.cpp)
    int32_t              ts_min_duration  = 0;

    // ---- Frontend ----
    int32_t     fe_sample_rate  = 0;
    int32_t     fe_n_fft        = 0;
    int32_t     fe_win_length   = 0;
    int32_t     fe_hop_length   = 0;
    float       fe_pre_emphasis = 0.0f;
    float       fe_f_min        = 0.0f;
    float       fe_f_max        = 0.0f;
    float       fe_dither       = 0.0f;
    std::string fe_pad_mode;
    std::string fe_normalize;
};

transcribe_status read_hparams(const gguf_context * gguf, HParams & hp);

// Subsampling: conv0 (1 -> C, k s p), then per stage s >= 1 a depthwise
// conv (index 3s-1) and a pointwise 1x1 conv (index 3s) of the reference's
// nn.ModuleList (activations sit at the other indices).
struct PreEncode {
    ggml_tensor *              conv0_w = nullptr;  // [k, k, 1, C]
    ggml_tensor *              conv0_b = nullptr;  // [C]
    std::vector<ggml_tensor *> dw_w;               // [k, k, 1, C]
    std::vector<ggml_tensor *> dw_b;               // [C]
    std::vector<ggml_tensor *> pw_w;               // [1, 1, C, C]
    std::vector<ggml_tensor *> pw_b;               // [C]
    ggml_tensor *              out_w = nullptr;    // [C * F', d]
    ggml_tensor *              out_b = nullptr;    // [d]
};

struct EncBlock {
    ggml_tensor * norm_ff1_w = nullptr;
    ggml_tensor * ff1_gate_w = nullptr;
    ggml_tensor * ff1_gate_b = nullptr;
    ggml_tensor * ff1_up_w   = nullptr;
    ggml_tensor * ff1_up_b   = nullptr;
    ggml_tensor * ff1_down_w = nullptr;
    ggml_tensor * ff1_down_b = nullptr;

    ggml_tensor * norm_attn_w = nullptr;
    ggml_tensor * attn_q_w    = nullptr;
    ggml_tensor * attn_k_w    = nullptr;
    ggml_tensor * attn_v_w    = nullptr;
    ggml_tensor * attn_out_w  = nullptr;
    ggml_tensor * attn_out_b  = nullptr;
    ggml_tensor * attn_q_norm = nullptr;  // [head_dim]
    ggml_tensor * attn_k_norm = nullptr;  // [head_dim]

    ggml_tensor * norm_conv_w   = nullptr;
    ggml_tensor * conv_pw1_w    = nullptr;  // [d, 2d]
    ggml_tensor * conv_pw1_b    = nullptr;
    ggml_tensor * conv_dw_w     = nullptr;  // [k, 1, d] (F32)
    ggml_tensor * conv_dw_b     = nullptr;
    ggml_tensor * conv_bn_w     = nullptr;
    ggml_tensor * conv_bn_b     = nullptr;
    ggml_tensor * conv_bn_rm    = nullptr;
    ggml_tensor * conv_bn_rv    = nullptr;
    ggml_tensor * conv_pw2_w    = nullptr;  // [d, d]
    ggml_tensor * conv_pw2_b    = nullptr;
    // BatchNorm (eval) as x * alpha + beta, computed at load (torch's
    // batch_norm_cpu_collect_linear_and_constant_terms), in their own buffer.
    ggml_tensor * conv_bn_alpha = nullptr;
    ggml_tensor * conv_bn_beta  = nullptr;

    ggml_tensor * norm_ff2_w = nullptr;
    ggml_tensor * ff2_gate_w = nullptr;
    ggml_tensor * ff2_gate_b = nullptr;
    ggml_tensor * ff2_up_w   = nullptr;
    ggml_tensor * ff2_up_b   = nullptr;
    ggml_tensor * ff2_down_w = nullptr;
    ggml_tensor * ff2_down_b = nullptr;

    // Load-time packs (null = not packed): views aliasing the adjacent
    // weights above, nothing copied (pack_weights in model.cpp).
    ggml_tensor * attn_qkv_w = nullptr;  // [d, 3d] = q || k || v
    ggml_tensor * ff1_gu_w   = nullptr;  // [d, 2 ff] = gate || up
    ggml_tensor * ff1_gu_b   = nullptr;  // [2 ff]
    ggml_tensor * ff2_gu_w   = nullptr;
    ggml_tensor * ff2_gu_b   = nullptr;
};

struct DecBlock {
    ggml_tensor * norm_self_w  = nullptr;
    ggml_tensor * self_q_w     = nullptr;  // [D, H*hd]
    ggml_tensor * self_k_w     = nullptr;  // [D, Hkv*hd]
    ggml_tensor * self_v_w     = nullptr;  // [D, Hkv*hd]
    ggml_tensor * self_o_w     = nullptr;  // [H*hd, D]
    ggml_tensor * self_q_norm  = nullptr;  // [hd]
    ggml_tensor * self_k_norm  = nullptr;  // [hd]
    ggml_tensor * norm_cross_w = nullptr;
    ggml_tensor * cross_q_w    = nullptr;
    ggml_tensor * cross_k_w    = nullptr;
    ggml_tensor * cross_v_w    = nullptr;
    ggml_tensor * cross_o_w    = nullptr;
    ggml_tensor * cross_q_norm = nullptr;
    ggml_tensor * cross_k_norm = nullptr;
    ggml_tensor * norm_ff_w    = nullptr;
    ggml_tensor * ff_gate_w    = nullptr;
    ggml_tensor * ff_up_w      = nullptr;
    ggml_tensor * ff_down_w    = nullptr;
    // Load-time packs (see EncBlock).
    ggml_tensor * self_qkv_w   = nullptr;  // [D, (H + 2 Hkv) hd] = q || k || v
    ggml_tensor * ff_gu_w      = nullptr;  // [D, 2 dff] = gate || up
};

struct BoundaryBlock {
    ggml_tensor * norm_w = nullptr;  // GroupNorm(1) affine [H]
    ggml_tensor * norm_b = nullptr;
    ggml_tensor * conv_w = nullptr;  // [k, H, H]
    ggml_tensor * conv_b = nullptr;
    ggml_tensor * pw_w   = nullptr;  // [H, H]
    ggml_tensor * pw_b   = nullptr;
};

struct Weights {
    PreEncode             pre_encode;
    std::vector<EncBlock> blocks;
    ggml_tensor *         enc_final_norm = nullptr;

    ggml_tensor *         enc_dec_proj = nullptr;  // [d_enc, D]
    ggml_tensor *         dec_embed    = nullptr;  // [D, vocab] (tied LM head)
    std::vector<DecBlock> dec_blocks;
    ggml_tensor *         dec_final_norm = nullptr;

    // Word-timestamp CTC head (on the output of block ctc_layer).
    ggml_tensor * ctc_w = nullptr;  // [d_enc, n_classes]
    ggml_tensor * ctc_b = nullptr;

    // Word boundary head.
    ggml_tensor *              wbh_enc_proj_w = nullptr;  // [d_enc, H]
    ggml_tensor *              wbh_enc_proj_b = nullptr;
    ggml_tensor *              wbh_subframe   = nullptr;  // [H, sub_factor]
    ggml_tensor *              wbh_mel_proj_w = nullptr;  // [k, n_mels, H]
    ggml_tensor *              wbh_mel_proj_b = nullptr;
    std::vector<BoundaryBlock> wbh_blocks;
    ggml_tensor *              wbh_cls_w = nullptr;  // [H, 2]
    ggml_tensor *              wbh_cls_b = nullptr;

    // Every weight slot, for the load-time BF16/F16 -> F32 promotion.
    std::vector<ggml_tensor **> all_slots();
};

transcribe_status build_weights(ggml_context * ctx_meta, const HParams & hp, Weights & w);

}  // namespace transcribe::cohere_v2
