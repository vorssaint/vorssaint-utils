// arch/cohere_v2/weights.cpp - read_hparams and build_weights for
// Cohere Transcribe 2. Every key / tensor name is the one
// scripts/convert-cohere_v2.py writes.

#include "weights.h"

#include "ggml.h"
#include "gguf.h"
#include "transcribe-log.h"
#include "transcribe-meta.h"
#include "transcribe-weights-util.h"

#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <initializer_list>
#include <string>

namespace transcribe::cohere_v2 {

namespace {

constexpr const char * kTag = "cohere_v2";

#define CV2_KV(prefix, key) (prefix key)
#define CV2_STATUS(expr)                                     \
    do {                                                     \
        if (const auto _st = (expr); _st != TRANSCRIBE_OK) { \
            return _st;                                      \
        }                                                    \
    } while (0)

transcribe_status req_u32(const gguf_context * g, const char * key, int32_t & out) {
    return read_required_u32_kv(g, key, kTag, out);
}

transcribe_status req_f32(const gguf_context * g, const char * key, float & out) {
    return read_required_f32_kv(g, key, kTag, out);
}

transcribe_status req_str(const gguf_context * g, const char * key, std::string & out) {
    return read_required_string_kv(g, key, kTag, out);
}

transcribe_status req_strs(const gguf_context * g, const char * key, std::vector<std::string> & out) {
    if (read_string_array_kv(g, key, out) != KvResult::Ok) {
        log_msg(TRANSCRIBE_LOG_LEVEL_ERROR, "%s: missing or malformed string array \"%s\"", kTag, key);
        return TRANSCRIBE_ERR_GGUF;
    }
    return TRANSCRIBE_OK;
}

transcribe_status req_i32s(const gguf_context * g, const char * key, std::vector<int32_t> & out) {
    if (read_int32_array_kv(g, key, out) != KvResult::Ok) {
        log_msg(TRANSCRIBE_LOG_LEVEL_ERROR, "%s: missing or malformed int32 array \"%s\"", kTag, key);
        return TRANSCRIBE_ERR_GGUF;
    }
    return TRANSCRIBE_OK;
}

transcribe_status req_token(const gguf_context * g, const char * key, int32_t & out) {
    int v = -1;
    if (read_token_id_kv(g, key, v) != KvResult::Ok) {
        log_msg(TRANSCRIBE_LOG_LEVEL_ERROR, "%s: missing or malformed token id \"%s\"", kTag, key);
        return TRANSCRIBE_ERR_GGUF;
    }
    out = v;
    return TRANSCRIBE_OK;
}

// The converter stores processor floats (Python f64 in processor_config.json)
// as f32. The alignment DP works in f64 with the Python value, so recover it
// as the shortest decimal that round-trips to the stored f32 (what the JSON
// held), parsed as a double: f32(0.05) -> "0.05" -> 0.05.
double python_float_from_f32(float v) {
    char buf[64];
    for (int prec = 1; prec <= 9; ++prec) {
        std::snprintf(buf, sizeof(buf), "%.*g", prec, static_cast<double>(v));
        if (std::strtof(buf, nullptr) == v) {
            return std::strtod(buf, nullptr);
        }
    }
    return static_cast<double>(v);
}

}  // namespace

transcribe_status read_hparams(const gguf_context * g, HParams & hp) {
    if (g == nullptr) {
        return TRANSCRIBE_ERR_INVALID_ARG;
    }
#define E "stt.cohere_v2.encoder."
    CV2_STATUS(req_u32(g, E "n_layers", hp.enc_n_layers));
    CV2_STATUS(req_u32(g, E "d_model", hp.enc_d_model));
    CV2_STATUS(req_u32(g, E "n_heads", hp.enc_n_heads));
    CV2_STATUS(req_u32(g, E "head_dim", hp.enc_head_dim));
    CV2_STATUS(req_u32(g, E "d_ff", hp.enc_d_ff));
    CV2_STATUS(read_optional_bool_kv(g, E "mlp_bias", kTag, true, hp.enc_mlp_bias));
    CV2_STATUS(req_f32(g, E "ffn_residual_scale", hp.enc_ffn_scale));
    CV2_STATUS(req_f32(g, E "rms_norm_eps", hp.enc_rms_eps));
    CV2_STATUS(read_optional_bool_kv(g, E "attention_output_bias", kTag, true, hp.enc_attn_out_bias));
    CV2_STATUS(req_f32(g, E "rope_theta", hp.enc_rope_theta));
    CV2_STATUS(req_u32(g, E "max_position_embeddings", hp.enc_max_pos));
    CV2_STATUS(req_u32(g, E "conv_kernel", hp.enc_conv_kernel));
    CV2_STATUS(read_optional_bool_kv(g, E "conv_bias", kTag, true, hp.enc_conv_bias));
    CV2_STATUS(req_f32(g, E "conv_bn_eps", hp.enc_bn_eps));
    CV2_STATUS(req_u32(g, E "subsampling_factor", hp.sub_factor));
    CV2_STATUS(req_u32(g, E "subsampling_channels", hp.sub_channels));
    CV2_STATUS(req_u32(g, E "subsampling_kernel", hp.sub_kernel));
    CV2_STATUS(req_u32(g, E "subsampling_stride", hp.sub_stride));
    CV2_STATUS(req_u32(g, E "num_mel_bins", hp.n_mels));
    {
        std::string s;
        CV2_STATUS(req_str(g, E "ffn_act", s));
        if (s != "swiglu_silu") {
            log_msg(TRANSCRIBE_LOG_LEVEL_ERROR, "%s: unsupported encoder ffn_act \"%s\"", kTag, s.c_str());
            return TRANSCRIBE_ERR_GGUF;
        }
        CV2_STATUS(req_str(g, E "norm", s));
        if (s != "rms_norm") {
            log_msg(TRANSCRIBE_LOG_LEVEL_ERROR, "%s: unsupported encoder norm \"%s\"", kTag, s.c_str());
            return TRANSCRIBE_ERR_GGUF;
        }
        CV2_STATUS(req_str(g, E "rope_style", s));
        if (s != "neox") {
            log_msg(TRANSCRIBE_LOG_LEVEL_ERROR, "%s: unsupported encoder rope_style \"%s\"", kTag, s.c_str());
            return TRANSCRIBE_ERR_GGUF;
        }
        CV2_STATUS(req_str(g, E "conv_act", s));
        if (s != "silu") {
            log_msg(TRANSCRIBE_LOG_LEVEL_ERROR, "%s: unsupported encoder conv_act \"%s\"", kTag, s.c_str());
            return TRANSCRIBE_ERR_GGUF;
        }
        CV2_STATUS(req_str(g, E "subsampling_act", s));
        if (s != "silu") {
            log_msg(TRANSCRIBE_LOG_LEVEL_ERROR, "%s: unsupported subsampling_act \"%s\"", kTag, s.c_str());
            return TRANSCRIBE_ERR_GGUF;
        }
        bool b = false;
        CV2_STATUS(read_optional_bool_kv(g, E "attention_bias", kTag, false, b));
        if (b) {
            log_msg(TRANSCRIBE_LOG_LEVEL_ERROR, "%s: encoder q/k/v biases are not supported", kTag);
            return TRANSCRIBE_ERR_GGUF;
        }
        CV2_STATUS(read_optional_bool_kv(g, E "qk_norm", kTag, true, b));
        if (!b) {
            log_msg(TRANSCRIBE_LOG_LEVEL_ERROR, "%s: encoder without qk_norm is not supported", kTag);
            return TRANSCRIBE_ERR_GGUF;
        }
    }
#undef E

#define D "stt.cohere_v2.decoder."
    CV2_STATUS(req_u32(g, D "n_layers", hp.dec_n_layers));
    CV2_STATUS(req_u32(g, D "d_model", hp.dec_d_model));
    CV2_STATUS(req_u32(g, D "n_heads", hp.dec_n_heads));
    CV2_STATUS(req_u32(g, D "n_kv_heads", hp.dec_n_kv_heads));
    CV2_STATUS(req_u32(g, D "head_dim", hp.dec_head_dim));
    CV2_STATUS(req_u32(g, D "d_ff", hp.dec_d_ff));
    CV2_STATUS(req_f32(g, D "rms_norm_eps", hp.dec_rms_eps));
    CV2_STATUS(req_f32(g, D "rope_theta", hp.dec_rope_theta));
    CV2_STATUS(req_u32(g, D "max_position_embeddings", hp.dec_max_pos));
    CV2_STATUS(req_u32(g, D "vocab_size", hp.vocab_size));
    {
        int32_t cross_heads = 0;
        CV2_STATUS(req_u32(g, D "cross_n_heads", cross_heads));
        int32_t enc_d = 0;
        CV2_STATUS(req_u32(g, D "encoder_d_model", enc_d));
        bool b = false;
        CV2_STATUS(read_optional_bool_kv(g, D "mlp_bias", kTag, false, b));
        bool attn_bias = false;
        CV2_STATUS(read_optional_bool_kv(g, D "attention_bias", kTag, false, attn_bias));
        bool tied = true;
        CV2_STATUS(read_optional_bool_kv(g, D "tied_head", kTag, true, tied));
        std::string s;
        CV2_STATUS(req_str(g, D "rope_style", s));
        if (cross_heads != hp.dec_n_heads || enc_d != hp.enc_d_model || b || attn_bias || !tied || s != "neox") {
            log_msg(TRANSCRIBE_LOG_LEVEL_ERROR,
                    "%s: unsupported decoder layout (cross heads %d, encoder_d_model %d, mlp_bias %d, "
                    "attention_bias %d, tied %d, rope %s)",
                    kTag, cross_heads, enc_d, b ? 1 : 0, attn_bias ? 1 : 0, tied ? 1 : 0, s.c_str());
            return TRANSCRIBE_ERR_GGUF;
        }
    }
#undef D

    CV2_STATUS(req_u32(g, "stt.cohere_v2.decoder_start_token_id", hp.decoder_start_token_id));
    CV2_STATUS(req_u32(g, "stt.cohere_v2.generation.max_length", hp.gen_max_length));
    CV2_STATUS(req_token(g, "tokenizer.ggml.eos_token_id", hp.eos_id));
    CV2_STATUS(req_token(g, "tokenizer.ggml.bos_token_id", hp.bos_id));
    CV2_STATUS(req_token(g, "tokenizer.ggml.padding_token_id", hp.pad_id));
    CV2_STATUS(req_token(g, "tokenizer.ggml.unknown_token_id", hp.unk_id));

#define P "stt.cohere_v2.prompt."
    CV2_STATUS(req_i32s(g, P "prefix_token_ids", hp.prompt_prefix_ids));
    CV2_STATUS(req_strs(g, P "languages", hp.prompt_languages));
    CV2_STATUS(req_i32s(g, P "language_token_ids", hp.prompt_language_ids));
    CV2_STATUS(req_u32(g, P "auto_language_token_id", hp.prompt_auto_language_id));
    CV2_STATUS(req_strs(g, P "transcript_styles", hp.prompt_styles));
    CV2_STATUS(req_i32s(g, P "transcript_style_token_ids", hp.prompt_style_ids));
    CV2_STATUS(req_str(g, P "default_transcript_style", hp.prompt_default_style));
#undef P
    CV2_STATUS(req_strs(g, "stt.cohere_v2.no_space_languages", hp.no_space_languages));

    CV2_STATUS(req_f32(g, "stt.cohere_v2.chunk.max_audio_clip_s", hp.chunk_max_audio_clip_s));
    CV2_STATUS(req_f32(g, "stt.cohere_v2.chunk.overlap_s", hp.chunk_overlap_s));
    CV2_STATUS(req_u32(g, "stt.cohere_v2.chunk.energy_window_samples", hp.chunk_energy_window));

#define T "stt.cohere_v2.ts."
    CV2_STATUS(req_u32(g, T "ctc.layer", hp.ctc_layer));
    CV2_STATUS(req_u32(g, T "ctc.n_classes", hp.ctc_n_classes));
    CV2_STATUS(req_u32(g, T "boundary.layer", hp.wbh_layer));
    CV2_STATUS(req_u32(g, T "boundary.hidden_size", hp.wbh_hidden));
    CV2_STATUS(req_u32(g, T "boundary.kernel_size", hp.wbh_kernel));
    CV2_STATUS(req_i32s(g, T "boundary.dilations", hp.wbh_dilations));
    CV2_STATUS(req_u32(g, T "boundary.mel_proj_kernel", hp.wbh_mel_kernel));
    CV2_STATUS(req_f32(g, T "boundary.group_norm_eps", hp.wbh_gn_eps));
    CV2_STATUS(req_u32(g, T "subsampling_factor", hp.ts_sub_factor));
    CV2_STATUS(req_u32(g, T "window_frames", hp.ts_window_frames));
    CV2_STATUS(req_u32(g, T "min_duration_frames", hp.ts_min_duration));
    {
        float pen = 0.0f;
        CV2_STATUS(req_f32(g, T "penalty", pen));
        hp.ts_penalty  = python_float_from_f32(pen);
        int32_t groups = 0;
        CV2_STATUS(req_u32(g, T "boundary.group_norm_groups", groups));
        std::string act;
        CV2_STATUS(req_str(g, T "boundary.act", act));
        if (groups != 1 || act != "gelu_erf") {
            log_msg(TRANSCRIBE_LOG_LEVEL_ERROR, "%s: unsupported boundary head (groups %d, act %s)", kTag, groups,
                    act.c_str());
            return TRANSCRIBE_ERR_GGUF;
        }
    }
#undef T
    CV2_STATUS(req_u32(g, "stt.cohere_v2.ctc.blank_id", hp.ctc_blank_id));

    // Frontend.
    {
        std::string type, window;
        CV2_STATUS(req_str(g, "stt.frontend.type", type));
        CV2_STATUS(req_str(g, "stt.frontend.window", window));
        int32_t fe_mels = 0;
        CV2_STATUS(req_u32(g, "stt.frontend.num_mels", fe_mels));
        CV2_STATUS(req_u32(g, "stt.frontend.sample_rate", hp.fe_sample_rate));
        CV2_STATUS(req_u32(g, "stt.frontend.n_fft", hp.fe_n_fft));
        CV2_STATUS(req_u32(g, "stt.frontend.win_length", hp.fe_win_length));
        CV2_STATUS(req_u32(g, "stt.frontend.hop_length", hp.fe_hop_length));
        CV2_STATUS(req_str(g, "stt.frontend.normalize", hp.fe_normalize));
        CV2_STATUS(req_f32(g, "stt.frontend.dither", hp.fe_dither));
        CV2_STATUS(req_f32(g, "stt.frontend.pre_emphasis", hp.fe_pre_emphasis));
        CV2_STATUS(req_f32(g, "stt.frontend.f_min", hp.fe_f_min));
        CV2_STATUS(req_f32(g, "stt.frontend.f_max", hp.fe_f_max));
        CV2_STATUS(read_optional_string_kv(g, "stt.frontend.pad_mode", kTag, "constant", hp.fe_pad_mode));
        if (type != "mel" || window != "hann" || hp.fe_normalize != "per_feature" || hp.fe_pad_mode != "constant" ||
            fe_mels != hp.n_mels) {
            log_msg(TRANSCRIBE_LOG_LEVEL_ERROR,
                    "%s: unsupported frontend (type %s, window %s, normalize %s, pad %s, mels %d vs encoder %d)", kTag,
                    type.c_str(), window.c_str(), hp.fe_normalize.c_str(), hp.fe_pad_mode.c_str(), fe_mels, hp.n_mels);
            return TRANSCRIBE_ERR_GGUF;
        }
        if (hp.fe_dither != 0.0f) {
            // The family runs without dither (owner decision); a converter
            // that wrote a nonzero value is ignored, not honored.
            log_msg(TRANSCRIBE_LOG_LEVEL_WARN, "%s: stt.frontend.dither=%g ignored (no dither)", kTag,
                    static_cast<double>(hp.fe_dither));
            hp.fe_dither = 0.0f;
        }
    }

    // Cross-field invariants.
    if (hp.enc_n_layers <= 0 || hp.enc_d_model <= 0 || hp.enc_n_heads <= 0 || hp.enc_head_dim <= 0 ||
        hp.enc_d_ff <= 0 || hp.enc_conv_kernel <= 0 || (hp.enc_conv_kernel % 2) == 0 ||
        hp.enc_head_dim * hp.enc_n_heads != hp.enc_d_model || (hp.enc_head_dim % 2) != 0) {
        log_msg(TRANSCRIBE_LOG_LEVEL_ERROR, "%s: invalid encoder dimensions", kTag);
        return TRANSCRIBE_ERR_GGUF;
    }
    if (hp.sub_stride < 2 || hp.sub_kernel <= 0 || (hp.sub_kernel % 2) == 0 || hp.sub_channels <= 0 ||
        hp.sub_factor <= 1) {
        log_msg(TRANSCRIBE_LOG_LEVEL_ERROR, "%s: invalid subsampling parameters", kTag);
        return TRANSCRIBE_ERR_GGUF;
    }
    {
        // The reference builds int(log2(factor)) stride-s stages.
        int n = 0;
        for (int f = hp.sub_factor; f > 1; f >>= 1) {
            ++n;
        }
        int prod = 1;
        for (int i = 0; i < n; ++i) {
            prod *= hp.sub_stride;
        }
        if ((1 << n) != hp.sub_factor || prod != hp.sub_factor) {
            log_msg(TRANSCRIBE_LOG_LEVEL_ERROR, "%s: subsampling factor %d is not stride^log2(factor)", kTag,
                    hp.sub_factor);
            return TRANSCRIBE_ERR_GGUF;
        }
        hp.sub_n_stages = n;
    }
    if (hp.dec_n_layers <= 0 || hp.dec_d_model <= 0 || hp.dec_n_heads <= 0 || hp.dec_n_kv_heads <= 0 ||
        hp.dec_head_dim <= 0 || hp.dec_d_ff <= 0 || (hp.dec_n_heads % hp.dec_n_kv_heads) != 0 ||
        (hp.dec_head_dim % 2) != 0) {
        log_msg(TRANSCRIBE_LOG_LEVEL_ERROR, "%s: invalid decoder dimensions", kTag);
        return TRANSCRIBE_ERR_GGUF;
    }
    if (hp.gen_max_length <= static_cast<int32_t>(hp.prompt_prefix_ids.size()) + 2) {
        log_msg(TRANSCRIBE_LOG_LEVEL_ERROR, "%s: generation.max_length %d leaves no room after the prompt", kTag,
                hp.gen_max_length);
        return TRANSCRIBE_ERR_GGUF;
    }
    if (hp.prompt_prefix_ids.empty() || hp.prompt_languages.size() != hp.prompt_language_ids.size() ||
        hp.prompt_styles.size() != hp.prompt_style_ids.size() || hp.prompt_styles.empty()) {
        log_msg(TRANSCRIBE_LOG_LEVEL_ERROR, "%s: malformed prompt KVs", kTag);
        return TRANSCRIBE_ERR_GGUF;
    }
    {
        bool found = false;
        for (const auto & s : hp.prompt_styles) {
            found = found || s == hp.prompt_default_style;
        }
        if (!found) {
            log_msg(TRANSCRIBE_LOG_LEVEL_ERROR, "%s: default transcript style \"%s\" is not a listed style", kTag,
                    hp.prompt_default_style.c_str());
            return TRANSCRIBE_ERR_GGUF;
        }
    }
    if (hp.ctc_layer < 0 || hp.ctc_layer >= hp.enc_n_layers || hp.wbh_layer < 0 || hp.wbh_layer >= hp.enc_n_layers ||
        hp.ctc_n_classes <= 0 || hp.ctc_blank_id != hp.ctc_n_classes - 1 || hp.wbh_hidden <= 0 || hp.wbh_kernel <= 0 ||
        (hp.wbh_kernel % 2) == 0 || hp.wbh_mel_kernel <= 0 || (hp.wbh_mel_kernel % 2) == 0 ||
        hp.wbh_dilations.empty() || hp.ts_sub_factor != hp.sub_factor) {
        log_msg(TRANSCRIBE_LOG_LEVEL_ERROR, "%s: invalid word-timestamp head parameters", kTag);
        return TRANSCRIBE_ERR_GGUF;
    }
    if (hp.chunk_max_audio_clip_s <= 0.0f || hp.chunk_overlap_s < 0.0f || hp.chunk_energy_window <= 0) {
        log_msg(TRANSCRIBE_LOG_LEVEL_ERROR, "%s: invalid chunker parameters", kTag);
        return TRANSCRIBE_ERR_GGUF;
    }
    if (hp.fe_sample_rate <= 0 || hp.fe_n_fft <= 0 || hp.fe_win_length <= 0 || hp.fe_hop_length <= 0 ||
        hp.fe_win_length > hp.fe_n_fft || (hp.fe_n_fft & (hp.fe_n_fft - 1)) != 0) {
        log_msg(TRANSCRIBE_LOG_LEVEL_ERROR, "%s: invalid frontend dimensions", kTag);
        return TRANSCRIBE_ERR_GGUF;
    }
    if (hp.eos_id < 0 || hp.eos_id >= hp.vocab_size) {
        log_msg(TRANSCRIBE_LOG_LEVEL_ERROR, "%s: invalid eos token id %d", kTag, hp.eos_id);
        return TRANSCRIBE_ERR_GGUF;
    }
    return TRANSCRIBE_OK;
}

#undef CV2_STATUS
#undef CV2_KV

namespace {

using transcribe::weights::lname;

#define GET_F32(slot, name, ...)                                                                          \
    do {                                                                                                  \
        ggml_tensor * _t =                                                                                \
            transcribe::weights::find_tensor(ctx_meta, (name), { GGML_TYPE_F32 }, { __VA_ARGS__ }, kTag); \
        if (_t == nullptr)                                                                                \
            return TRANSCRIBE_ERR_GGUF;                                                                   \
        (slot) = _t;                                                                                      \
    } while (0)

#define GET_CONV(slot, name, ...)                                                                              \
    do {                                                                                                       \
        ggml_tensor * _t = transcribe::weights::find_tensor(ctx_meta, (name), { TRANSCRIBE_QUANT_CONV_TYPES }, \
                                                            { __VA_ARGS__ }, kTag);                            \
        if (_t == nullptr)                                                                                     \
            return TRANSCRIBE_ERR_GGUF;                                                                        \
        (slot) = _t;                                                                                           \
    } while (0)

#define GET_LIN(slot, name, ...)                                                                                 \
    do {                                                                                                         \
        ggml_tensor * _t = transcribe::weights::find_tensor(ctx_meta, (name), { TRANSCRIBE_QUANT_LINEAR_TYPES }, \
                                                            { __VA_ARGS__ }, kTag);                              \
        if (_t == nullptr)                                                                                       \
            return TRANSCRIBE_ERR_GGUF;                                                                          \
        (slot) = _t;                                                                                             \
    } while (0)

}  // namespace

std::vector<ggml_tensor **> Weights::all_slots() {
    std::vector<ggml_tensor **> s;
    auto                        add = [&](ggml_tensor *& t) {
        if (t != nullptr) {
            s.push_back(&t);
        }
    };
    add(pre_encode.conv0_w);
    add(pre_encode.conv0_b);
    for (size_t i = 0; i < pre_encode.dw_w.size(); ++i) {
        add(pre_encode.dw_w[i]);
        add(pre_encode.dw_b[i]);
        add(pre_encode.pw_w[i]);
        add(pre_encode.pw_b[i]);
    }
    add(pre_encode.out_w);
    add(pre_encode.out_b);
    for (auto & b : blocks) {
        for (ggml_tensor ** p :
             { &b.norm_ff1_w, &b.ff1_gate_w,  &b.ff1_gate_b,  &b.ff1_up_w,    &b.ff1_up_b,   &b.ff1_down_w,
               &b.ff1_down_b, &b.norm_attn_w, &b.attn_q_w,    &b.attn_k_w,    &b.attn_v_w,   &b.attn_out_w,
               &b.attn_out_b, &b.attn_q_norm, &b.attn_k_norm, &b.norm_conv_w, &b.conv_pw1_w, &b.conv_pw1_b,
               &b.conv_dw_w,  &b.conv_dw_b,   &b.conv_pw2_w,  &b.conv_pw2_b,  &b.norm_ff2_w, &b.ff2_gate_w,
               &b.ff2_gate_b, &b.ff2_up_w,    &b.ff2_up_b,    &b.ff2_down_w,  &b.ff2_down_b }) {
            add(*p);
        }
    }
    add(enc_final_norm);
    add(enc_dec_proj);
    add(dec_embed);
    for (auto & b : dec_blocks) {
        for (ggml_tensor ** p :
             { &b.norm_self_w, &b.self_q_w, &b.self_k_w, &b.self_v_w, &b.self_o_w, &b.self_q_norm, &b.self_k_norm,
               &b.norm_cross_w, &b.cross_q_w, &b.cross_k_w, &b.cross_v_w, &b.cross_o_w, &b.cross_q_norm,
               &b.cross_k_norm, &b.norm_ff_w, &b.ff_gate_w, &b.ff_up_w, &b.ff_down_w }) {
            add(*p);
        }
    }
    add(dec_final_norm);
    add(ctc_w);
    add(ctc_b);
    add(wbh_enc_proj_w);
    add(wbh_enc_proj_b);
    add(wbh_subframe);
    add(wbh_mel_proj_w);
    add(wbh_mel_proj_b);
    for (auto & b : wbh_blocks) {
        add(b.norm_w);
        add(b.norm_b);
        add(b.conv_w);
        add(b.conv_b);
        add(b.pw_w);
        add(b.pw_b);
    }
    add(wbh_cls_w);
    add(wbh_cls_b);
    return s;
}

transcribe_status build_weights(ggml_context * ctx_meta, const HParams & hp, Weights & w) {
    if (ctx_meta == nullptr) {
        return TRANSCRIBE_ERR_INVALID_ARG;
    }
    const int64_t C    = hp.sub_channels;
    const int64_t k    = hp.sub_kernel;
    const int64_t d    = hp.enc_d_model;
    const int64_t ff   = hp.enc_d_ff;
    const int64_t hd   = hp.enc_head_dim;
    const int64_t kc   = hp.enc_conv_kernel;
    const int64_t D    = hp.dec_d_model;
    const int64_t qd   = static_cast<int64_t>(hp.dec_n_heads) * hp.dec_head_dim;
    const int64_t kvd  = static_cast<int64_t>(hp.dec_n_kv_heads) * hp.dec_head_dim;
    const int64_t dhd  = hp.dec_head_dim;
    const int64_t dff  = hp.dec_d_ff;
    const int64_t V    = hp.vocab_size;
    const int64_t H    = hp.wbh_hidden;
    int64_t       freq = hp.n_mels;
    for (int s = 0; s < hp.sub_n_stages; ++s) {
        freq = (freq + 2 * ((k - 1) / 2) - k) / hp.sub_stride + 1;
    }

    // ----- subsampling -----
    GET_CONV(w.pre_encode.conv0_w, "enc.pre_encode.conv.0.weight", k, k, 1, C);
    GET_F32(w.pre_encode.conv0_b, "enc.pre_encode.conv.0.bias", C);
    const int n_rest = hp.sub_n_stages - 1;
    w.pre_encode.dw_w.assign(n_rest, nullptr);
    w.pre_encode.dw_b.assign(n_rest, nullptr);
    w.pre_encode.pw_w.assign(n_rest, nullptr);
    w.pre_encode.pw_b.assign(n_rest, nullptr);
    for (int s = 0; s < n_rest; ++s) {
        const int idw = 3 * (s + 1) - 1;
        const int ipw = 3 * (s + 1);
        GET_CONV(w.pre_encode.dw_w[s], lname("enc.pre_encode.conv.%d.weight", idw), k, k, 1, C);
        GET_F32(w.pre_encode.dw_b[s], lname("enc.pre_encode.conv.%d.bias", idw), C);
        GET_CONV(w.pre_encode.pw_w[s], lname("enc.pre_encode.conv.%d.weight", ipw), 1, 1, C, C);
        GET_F32(w.pre_encode.pw_b[s], lname("enc.pre_encode.conv.%d.bias", ipw), C);
    }
    GET_LIN(w.pre_encode.out_w, "enc.pre_encode.out.weight", C * freq, d);
    GET_F32(w.pre_encode.out_b, "enc.pre_encode.out.bias", d);

    // ----- encoder blocks -----
    w.blocks.assign(hp.enc_n_layers, EncBlock{});
    for (int i = 0; i < hp.enc_n_layers; ++i) {
        auto & b = w.blocks[i];
        GET_F32(b.norm_ff1_w, lname("enc.blocks.%d.norm_ff1.weight", i), d);
        GET_LIN(b.ff1_gate_w, lname("enc.blocks.%d.ff1.gate_proj.weight", i), d, ff);
        GET_LIN(b.ff1_up_w, lname("enc.blocks.%d.ff1.up_proj.weight", i), d, ff);
        GET_LIN(b.ff1_down_w, lname("enc.blocks.%d.ff1.down_proj.weight", i), ff, d);
        GET_F32(b.norm_ff2_w, lname("enc.blocks.%d.norm_ff2.weight", i), d);
        GET_LIN(b.ff2_gate_w, lname("enc.blocks.%d.ff2.gate_proj.weight", i), d, ff);
        GET_LIN(b.ff2_up_w, lname("enc.blocks.%d.ff2.up_proj.weight", i), d, ff);
        GET_LIN(b.ff2_down_w, lname("enc.blocks.%d.ff2.down_proj.weight", i), ff, d);
        if (hp.enc_mlp_bias) {
            GET_F32(b.ff1_gate_b, lname("enc.blocks.%d.ff1.gate_proj.bias", i), ff);
            GET_F32(b.ff1_up_b, lname("enc.blocks.%d.ff1.up_proj.bias", i), ff);
            GET_F32(b.ff1_down_b, lname("enc.blocks.%d.ff1.down_proj.bias", i), d);
            GET_F32(b.ff2_gate_b, lname("enc.blocks.%d.ff2.gate_proj.bias", i), ff);
            GET_F32(b.ff2_up_b, lname("enc.blocks.%d.ff2.up_proj.bias", i), ff);
            GET_F32(b.ff2_down_b, lname("enc.blocks.%d.ff2.down_proj.bias", i), d);
        }

        GET_F32(b.norm_attn_w, lname("enc.blocks.%d.norm_attn.weight", i), d);
        GET_LIN(b.attn_q_w, lname("enc.blocks.%d.attn.linear_q.weight", i), d, d);
        GET_LIN(b.attn_k_w, lname("enc.blocks.%d.attn.linear_k.weight", i), d, d);
        GET_LIN(b.attn_v_w, lname("enc.blocks.%d.attn.linear_v.weight", i), d, d);
        GET_LIN(b.attn_out_w, lname("enc.blocks.%d.attn.linear_out.weight", i), d, d);
        if (hp.enc_attn_out_bias) {
            GET_F32(b.attn_out_b, lname("enc.blocks.%d.attn.linear_out.bias", i), d);
        }
        GET_F32(b.attn_q_norm, lname("enc.blocks.%d.attn.q_norm.weight", i), hd);
        GET_F32(b.attn_k_norm, lname("enc.blocks.%d.attn.k_norm.weight", i), hd);

        GET_F32(b.norm_conv_w, lname("enc.blocks.%d.norm_conv.weight", i), d);
        GET_LIN(b.conv_pw1_w, lname("enc.blocks.%d.conv.pointwise1.weight", i), d, 2 * d);
        GET_CONV(b.conv_dw_w, lname("enc.blocks.%d.conv.depthwise.weight", i), kc, 1, d);
        GET_LIN(b.conv_pw2_w, lname("enc.blocks.%d.conv.pointwise2.weight", i), d, d);
        if (hp.enc_conv_bias) {
            GET_F32(b.conv_pw1_b, lname("enc.blocks.%d.conv.pointwise1.bias", i), 2 * d);
            GET_F32(b.conv_dw_b, lname("enc.blocks.%d.conv.depthwise.bias", i), d);
            GET_F32(b.conv_pw2_b, lname("enc.blocks.%d.conv.pointwise2.bias", i), d);
        }
        GET_F32(b.conv_bn_w, lname("enc.blocks.%d.conv.bn.weight", i), d);
        GET_F32(b.conv_bn_b, lname("enc.blocks.%d.conv.bn.bias", i), d);
        GET_F32(b.conv_bn_rm, lname("enc.blocks.%d.conv.bn.running_mean", i), d);
        GET_F32(b.conv_bn_rv, lname("enc.blocks.%d.conv.bn.running_var", i), d);
    }
    GET_F32(w.enc_final_norm, "enc.final_norm.weight", d);

    // ----- decoder -----
    GET_LIN(w.enc_dec_proj, "enc_dec_proj.weight", d, D);
    GET_LIN(w.dec_embed, "dec.embed.token.weight", D, V);
    w.dec_blocks.assign(hp.dec_n_layers, DecBlock{});
    for (int i = 0; i < hp.dec_n_layers; ++i) {
        auto & b = w.dec_blocks[i];
        GET_F32(b.norm_self_w, lname("dec.blocks.%d.norm_self.weight", i), D);
        GET_LIN(b.self_q_w, lname("dec.blocks.%d.self_attn.q.weight", i), D, qd);
        GET_LIN(b.self_k_w, lname("dec.blocks.%d.self_attn.k.weight", i), D, kvd);
        GET_LIN(b.self_v_w, lname("dec.blocks.%d.self_attn.v.weight", i), D, kvd);
        GET_LIN(b.self_o_w, lname("dec.blocks.%d.self_attn.out.weight", i), qd, D);
        GET_F32(b.self_q_norm, lname("dec.blocks.%d.self_attn.q_norm.weight", i), dhd);
        GET_F32(b.self_k_norm, lname("dec.blocks.%d.self_attn.k_norm.weight", i), dhd);
        GET_F32(b.norm_cross_w, lname("dec.blocks.%d.norm_cross.weight", i), D);
        GET_LIN(b.cross_q_w, lname("dec.blocks.%d.cross_attn.q.weight", i), D, qd);
        GET_LIN(b.cross_k_w, lname("dec.blocks.%d.cross_attn.k.weight", i), D, qd);
        GET_LIN(b.cross_v_w, lname("dec.blocks.%d.cross_attn.v.weight", i), D, qd);
        GET_LIN(b.cross_o_w, lname("dec.blocks.%d.cross_attn.out.weight", i), qd, D);
        GET_F32(b.cross_q_norm, lname("dec.blocks.%d.cross_attn.q_norm.weight", i), dhd);
        GET_F32(b.cross_k_norm, lname("dec.blocks.%d.cross_attn.k_norm.weight", i), dhd);
        GET_F32(b.norm_ff_w, lname("dec.blocks.%d.norm_ff.weight", i), D);
        GET_LIN(b.ff_gate_w, lname("dec.blocks.%d.ffn.gate_proj.weight", i), D, dff);
        GET_LIN(b.ff_up_w, lname("dec.blocks.%d.ffn.up_proj.weight", i), D, dff);
        GET_LIN(b.ff_down_w, lname("dec.blocks.%d.ffn.down_proj.weight", i), dff, D);
    }
    GET_F32(w.dec_final_norm, "dec.final_norm.weight", D);

    // ----- timestamp heads (F32 in every preset) -----
    GET_F32(w.ctc_w, "ts.ctc.weight", d, hp.ctc_n_classes);
    GET_F32(w.ctc_b, "ts.ctc.bias", hp.ctc_n_classes);
    GET_F32(w.wbh_enc_proj_w, "ts.boundary.enc_proj.weight", d, H);
    GET_F32(w.wbh_enc_proj_b, "ts.boundary.enc_proj.bias", H);
    GET_F32(w.wbh_subframe, "ts.boundary.subframe_emb", H, hp.sub_factor);
    GET_F32(w.wbh_mel_proj_w, "ts.boundary.mel_proj.weight", hp.wbh_mel_kernel, hp.n_mels, H);
    GET_F32(w.wbh_mel_proj_b, "ts.boundary.mel_proj.bias", H);
    w.wbh_blocks.assign(hp.wbh_dilations.size(), BoundaryBlock{});
    for (size_t j = 0; j < hp.wbh_dilations.size(); ++j) {
        auto &    b = w.wbh_blocks[j];
        const int i = static_cast<int>(j);
        GET_F32(b.norm_w, lname("ts.boundary.blocks.%d.norm.weight", i), H);
        GET_F32(b.norm_b, lname("ts.boundary.blocks.%d.norm.bias", i), H);
        GET_F32(b.conv_w, lname("ts.boundary.blocks.%d.conv.weight", i), hp.wbh_kernel, H, H);
        GET_F32(b.conv_b, lname("ts.boundary.blocks.%d.conv.bias", i), H);
        GET_F32(b.pw_w, lname("ts.boundary.blocks.%d.pw.weight", i), H, H);
        GET_F32(b.pw_b, lname("ts.boundary.blocks.%d.pw.bias", i), H);
    }
    GET_F32(w.wbh_cls_w, "ts.boundary.classifier.weight", H, 2);
    GET_F32(w.wbh_cls_b, "ts.boundary.classifier.bias", 2);
    return TRANSCRIBE_OK;
}

#undef GET_F32
#undef GET_CONV
#undef GET_LIN

}  // namespace transcribe::cohere_v2
