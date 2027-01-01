// arch/gigaam/weights.cpp - read_gigaam_hparams + build_gigaam_weights.
//
// Pattern follows arch/parakeet/weights.cpp: read every required KV
// from the GGUF, then validate the tensor catalog by name + shape using
// transcribe::weights::find_tensor.

#include "weights.h"

#include "ggml.h"
#include "gguf.h"
#include "transcribe-log.h"
#include "transcribe-meta.h"
#include "transcribe-weights-util.h"

#include <algorithm>
#include <cstdio>
#include <cstring>

namespace transcribe::gigaam {

namespace {

constexpr const char * kFamilyTag = "gigaam";

transcribe_status read_language_conditioning(const gguf_context * gguf, GigaamHParams & hp) {
    constexpr const char * dim_key  = "stt.gigaam.language.embedding_dim";
    constexpr const char * film_key = "stt.gigaam.language.film_layers";
    const auto             codes    = read_string_array_kv(gguf, "stt.gigaam.language.codes", hp.language_codes);
    if (codes == KvResult::Absent && gguf_find_key(gguf, dim_key) < 0 && gguf_find_key(gguf, film_key) < 0) {
        return TRANSCRIBE_OK;
    }

    if (codes != KvResult::Ok || hp.language_codes.empty() || hp.encoder_kind != EncoderKind::Zapformer ||
        hp.head_kind != HeadKind::RNNT ||
        read_required_u32_kv(gguf, dim_key, kFamilyTag, hp.language_dim) != TRANSCRIBE_OK || hp.language_dim <= 0 ||
        read_int32_array_kv(gguf, film_key, hp.film_layers) != KvResult::Ok || hp.film_layers.empty() ||
        !std::is_sorted(hp.film_layers.begin(), hp.film_layers.end()) ||
        std::adjacent_find(hp.film_layers.begin(), hp.film_layers.end()) != hp.film_layers.end() ||
        hp.film_layers.front() < 0 || hp.film_layers.back() >= hp.enc_n_layers) {
        log_msg(TRANSCRIBE_LOG_LEVEL_ERROR, "gigaam: invalid language conditioning metadata");
        return TRANSCRIBE_ERR_GGUF;
    }
    for (auto it = hp.language_codes.begin(); it != hp.language_codes.end(); ++it) {
        if (it->empty() || *it == "auto" || std::find(hp.language_codes.begin(), it, *it) != it) {
            log_msg(TRANSCRIBE_LOG_LEVEL_ERROR, "gigaam: invalid or duplicate language code '%s'", it->c_str());
            return TRANSCRIBE_ERR_GGUF;
        }
    }
    return TRANSCRIBE_OK;
}

}  // namespace

transcribe_status read_gigaam_hparams(const gguf_context * gguf, GigaamHParams & hp) {
    if (gguf == nullptr) {
        return TRANSCRIBE_ERR_INVALID_ARG;
    }

    // Head discriminator (drives RNN-T vs CTC reads below).
    {
        std::string head_kind_str;
        if (auto st = read_required_string_kv(gguf, "stt.gigaam.head_kind", kFamilyTag, head_kind_str);
            st != TRANSCRIBE_OK) {
            return st;
        }
        if (head_kind_str == "rnnt") {
            hp.head_kind = HeadKind::RNNT;
        } else if (head_kind_str == "ctc") {
            hp.head_kind = HeadKind::CTC;
        } else {
            log_msg(TRANSCRIBE_LOG_LEVEL_ERROR, "gigaam: unsupported stt.gigaam.head_kind=%s", head_kind_str.c_str());
            return TRANSCRIBE_ERR_GGUF;
        }
    }

    // Encoder family discriminator (absent -> Conformer for v3/Multilingual).
    {
        std::string enc_type;
        if (auto st = read_optional_string_kv(gguf, "stt.gigaam.encoder.type", kFamilyTag, "conformer", enc_type);
            st != TRANSCRIBE_OK) {
            return st;
        }
        if (enc_type == "conformer") {
            hp.encoder_kind = EncoderKind::Conformer;
        } else if (enc_type == "zapformer") {
            hp.encoder_kind = EncoderKind::Zapformer;
        } else {
            log_msg(TRANSCRIBE_LOG_LEVEL_ERROR,
                    "gigaam: unsupported stt.gigaam.encoder.type=%s (expected conformer or zapformer)",
                    enc_type.c_str());
            return TRANSCRIBE_ERR_GGUF;
        }
    }

    // Encoder. Keys both encoder kinds share.
    if (auto st = read_required_u32_kv(gguf, "stt.gigaam.encoder.n_layers", kFamilyTag, hp.enc_n_layers);
        st != TRANSCRIBE_OK) {
        return st;
    }
    if (auto st = read_required_u32_kv(gguf, "stt.gigaam.encoder.d_model", kFamilyTag, hp.enc_d_model);
        st != TRANSCRIBE_OK) {
        return st;
    }
    if (auto st =
            read_required_u32_kv(gguf, "stt.gigaam.encoder.subsampling_factor", kFamilyTag, hp.enc_subsampling_factor);
        st != TRANSCRIBE_OK) {
        return st;
    }
    if (auto st = read_required_u32_kv(gguf, "stt.gigaam.encoder.feat_in", kFamilyTag, hp.enc_feat_in);
        st != TRANSCRIBE_OK) {
        return st;
    }

    if (hp.encoder_kind == EncoderKind::Conformer) {
        if (auto st = read_required_u32_kv(gguf, "stt.gigaam.encoder.n_heads", kFamilyTag, hp.enc_n_heads);
            st != TRANSCRIBE_OK) {
            return st;
        }
        if (auto st = read_required_u32_kv(gguf, "stt.gigaam.encoder.d_ff", kFamilyTag, hp.enc_d_ff);
            st != TRANSCRIBE_OK) {
            return st;
        }
        if (auto st = read_required_u32_kv(gguf, "stt.gigaam.encoder.conv_kernel", kFamilyTag, hp.enc_conv_kernel);
            st != TRANSCRIBE_OK) {
            return st;
        }
        if (auto st =
                read_required_u32_kv(gguf, "stt.gigaam.encoder.subs_kernel_size", kFamilyTag, hp.enc_subs_kernel_size);
            st != TRANSCRIBE_OK) {
            return st;
        }
        if (auto st =
                read_required_u32_kv(gguf, "stt.gigaam.encoder.pos_emb_max_len", kFamilyTag, hp.enc_pos_emb_max_len);
            st != TRANSCRIBE_OK) {
            return st;
        }
        if (auto st = read_required_string_kv(gguf, "stt.gigaam.encoder.self_attention_model", kFamilyTag,
                                              hp.enc_self_attention_model);
            st != TRANSCRIBE_OK) {
            return st;
        }
        if (auto st =
                read_required_string_kv(gguf, "stt.gigaam.encoder.conv_norm_type", kFamilyTag, hp.enc_conv_norm_type);
            st != TRANSCRIBE_OK) {
            return st;
        }

        if (hp.enc_n_heads <= 0 || hp.enc_d_model % hp.enc_n_heads != 0) {
            log_msg(TRANSCRIBE_LOG_LEVEL_ERROR,
                    "gigaam: invariant d_model %% n_heads != 0 "
                    "(d_model=%d, n_heads=%d)",
                    hp.enc_d_model, hp.enc_n_heads);
            return TRANSCRIBE_ERR_GGUF;
        }
        if (hp.enc_self_attention_model != "rotary") {
            log_msg(TRANSCRIBE_LOG_LEVEL_ERROR, "gigaam: unsupported self_attention_model=%s (expected rotary)",
                    hp.enc_self_attention_model.c_str());
            return TRANSCRIBE_ERR_GGUF;
        }
        if (hp.enc_conv_norm_type != "layer_norm") {
            log_msg(TRANSCRIBE_LOG_LEVEL_ERROR, "gigaam: unsupported conv_norm_type=%s (expected layer_norm)",
                    hp.enc_conv_norm_type.c_str());
            return TRANSCRIBE_ERR_GGUF;
        }
    } else {
        // Zapformer (GigaAM-v4 and Multilingual-v2).
        std::string activation;
        if (auto st = read_optional_string_kv(gguf, "stt.gigaam.encoder.activation", kFamilyTag, "silu", activation);
            st != TRANSCRIBE_OK) {
            return st;
        }
        if (activation != "silu" && activation != "swish") {
            log_msg(TRANSCRIBE_LOG_LEVEL_ERROR, "gigaam: unsupported Zapformer activation '%s'", activation.c_str());
            return TRANSCRIBE_ERR_GGUF;
        }
        hp.zap_swish = activation == "swish";
        if (auto st = read_optional_bool_kv(gguf, "stt.gigaam.encoder.causal_frontend", kFamilyTag, true,
                                            hp.zap_causal_frontend);
            st != TRANSCRIBE_OK) {
            return st;
        }
        // The symmetric-padding frontend is built by the graph but no
        // checkpoint with it has been compared against the reference.
        if (!hp.zap_causal_frontend) {
            log_msg(TRANSCRIBE_LOG_LEVEL_ERROR,
                    "gigaam: stt.gigaam.encoder.causal_frontend=false is not supported (only the causal frontend of "
                    "GigaAM-v4 is validated)");
            return TRANSCRIBE_ERR_GGUF;
        }
        if (auto st =
                read_required_f32_kv(gguf, "stt.gigaam.encoder.out_norm.scale", kFamilyTag, hp.zap_out_norm_scale);
            st != TRANSCRIBE_OK) {
            return st;
        }
        if (auto st = read_required_f32_kv(gguf, "stt.gigaam.encoder.out_norm.eps", kFamilyTag, hp.zap_out_norm_eps);
            st != TRANSCRIBE_OK) {
            return st;
        }
        if (auto st = read_required_f32_kv(gguf, "stt.gigaam.encoder.rope_base", kFamilyTag, hp.zap_rope_base);
            st != TRANSCRIBE_OK) {
            return st;
        }

        auto req_i32_arr = [&](const char * key, std::vector<int32_t> & out) -> transcribe_status {
            if (read_int32_array_kv(gguf, key, out) != KvResult::Ok || out.empty()) {
                log_msg(TRANSCRIBE_LOG_LEVEL_ERROR,
                        "gigaam: required i32 array KV \"%s\" is missing, empty, or not an i32 array", key);
                return TRANSCRIBE_ERR_GGUF;
            }
            return TRANSCRIBE_OK;
        };
        auto req_f32_arr = [&](const char * key, std::vector<float> & out) -> transcribe_status {
            if (read_float32_array_kv(gguf, key, out) != KvResult::Ok || out.empty()) {
                log_msg(TRANSCRIBE_LOG_LEVEL_ERROR,
                        "gigaam: required f32 array KV \"%s\" is missing, empty, or not an f32 array", key);
                return TRANSCRIBE_ERR_GGUF;
            }
            return TRANSCRIBE_OK;
        };

        std::vector<int32_t> fe_ch, st_layers, st_dims, st_heads, st_qdim, st_vdim, st_ff, st_conv, st_ds;
        std::vector<float>   st_in_scales;
        if (auto st = req_i32_arr("stt.gigaam.encoder.frontend_channels", fe_ch); st != TRANSCRIBE_OK) {
            return st;
        }
        if (fe_ch.size() != 3 || *std::min_element(fe_ch.begin(), fe_ch.end()) <= 0 || hp.enc_d_model <= 0 ||
            hp.enc_feat_in < 7 || hp.enc_subsampling_factor != 4) {
            log_msg(TRANSCRIBE_LOG_LEVEL_ERROR, "gigaam: invalid Zapformer frontend dimensions");
            return TRANSCRIBE_ERR_GGUF;
        }
        for (int i = 0; i < 3; ++i) {
            hp.zap_fe_channels[i] = fe_ch[i];
        }
        if (auto st = req_i32_arr("stt.gigaam.encoder.stage_layers", st_layers); st != TRANSCRIBE_OK) {
            return st;
        }
        if (auto st = req_i32_arr("stt.gigaam.encoder.stage_dims", st_dims); st != TRANSCRIBE_OK) {
            return st;
        }
        if (auto st = req_i32_arr("stt.gigaam.encoder.stage_heads", st_heads); st != TRANSCRIBE_OK) {
            return st;
        }
        if (auto st = req_i32_arr("stt.gigaam.encoder.stage_qdim", st_qdim); st != TRANSCRIBE_OK) {
            return st;
        }
        if (auto st = req_i32_arr("stt.gigaam.encoder.stage_vdim", st_vdim); st != TRANSCRIBE_OK) {
            return st;
        }
        if (auto st = req_i32_arr("stt.gigaam.encoder.stage_ff_mult", st_ff); st != TRANSCRIBE_OK) {
            return st;
        }
        if (auto st = req_i32_arr("stt.gigaam.encoder.stage_conv_kernel", st_conv); st != TRANSCRIBE_OK) {
            return st;
        }
        if (auto st = req_i32_arr("stt.gigaam.encoder.stage_downsampling", st_ds); st != TRANSCRIBE_OK) {
            return st;
        }
        if (auto st = req_f32_arr("stt.gigaam.encoder.stage_input_scales", st_in_scales); st != TRANSCRIBE_OK) {
            return st;
        }

        const size_t                          n_stages       = st_layers.size();
        const std::pair<const char *, size_t> stage_arrays[] = {
            { "stage_dims",         st_dims.size()      },
            { "stage_heads",        st_heads.size()     },
            { "stage_qdim",         st_qdim.size()      },
            { "stage_vdim",         st_vdim.size()      },
            { "stage_ff_mult",      st_ff.size()        },
            { "stage_conv_kernel",  st_conv.size()      },
            { "stage_downsampling", st_ds.size()        },
            { "stage_input_scales", st_in_scales.size() },
        };
        for (const auto & [name, len] : stage_arrays) {
            if (len != n_stages) {
                log_msg(TRANSCRIBE_LOG_LEVEL_ERROR,
                        "gigaam: stt.gigaam.encoder.%s has %zu entries, expected %zu (the length of "
                        "stt.gigaam.encoder.stage_layers)",
                        name, len, n_stages);
                return TRANSCRIBE_ERR_GGUF;
            }
        }

        int64_t total_layers = 0;
        hp.zap_stages.resize(n_stages);
        for (size_t s = 0; s < n_stages; ++s) {
            auto & st       = hp.zap_stages[s];
            st.n_layers     = st_layers[s];
            st.dim          = st_dims[s];
            st.n_heads      = st_heads[s];
            st.qdim         = st_qdim[s];
            st.vdim         = st_vdim[s];
            st.ff_mult      = st_ff[s];
            st.conv_kernel  = st_conv[s];
            st.downsampling = st_ds[s];
            st.input_scale  = st_in_scales[s];
            total_layers += st.n_layers;
            char key[96];
            std::snprintf(key, sizeof(key), "stt.gigaam.encoder.stage_%zu.residual_scales", s);
            if (auto r = req_f32_arr(key, st.residual_scales); r != TRANSCRIBE_OK) {
                return r;
            }
            if (st.residual_scales.size() != static_cast<size_t>(st.n_layers) + 1) {
                log_msg(TRANSCRIBE_LOG_LEVEL_ERROR, "gigaam: stage %zu residual scale count does not match layers", s);
                return TRANSCRIBE_ERR_GGUF;
            }
            // Geometry the graph relies on: RoPE rotates query/key pairs (even
            // qdim), and the depthwise conv pads (k - 1) / 2 per side (odd k,
            // or 0 for no conv module).
            if (st.n_layers < 0 || st.dim <= 0 || st.n_heads <= 0 || st.qdim <= 0 || st.qdim % 2 != 0 || st.vdim <= 0 ||
                st.ff_mult <= 0 || st.conv_kernel < 0 || (st.conv_kernel > 0 && st.conv_kernel % 2 == 0) ||
                st.downsampling < 1) {
                log_msg(TRANSCRIBE_LOG_LEVEL_ERROR,
                        "gigaam: stage %zu has unsupported geometry (layers=%d dim=%d heads=%d qdim=%d vdim=%d "
                        "ff_mult=%d conv_kernel=%d downsampling=%d)",
                        s, st.n_layers, st.dim, st.n_heads, st.qdim, st.vdim, st.ff_mult, st.conv_kernel,
                        st.downsampling);
                return TRANSCRIBE_ERR_GGUF;
            }
        }
        if (n_stages == 0) {
            log_msg(TRANSCRIBE_LOG_LEVEL_ERROR, "gigaam: zapformer has no stages");
            return TRANSCRIBE_ERR_GGUF;
        }
        // Frames are padded to the largest downsampling factor, and the graph
        // masks the padded tail only in full-rate stages (factor 1). A stage at
        // the largest factor sees no padded group start once the pad is
        // zeroed; an intermediate factor (1 < ds < max) would, and the graph
        // does not mask it, so only 1 and the largest are accepted.
        int32_t max_ds = 1;
        for (const auto & st : hp.zap_stages) {
            max_ds = std::max(max_ds, st.downsampling);
        }
        for (size_t s = 0; s < n_stages; ++s) {
            const int32_t ds = hp.zap_stages[s].downsampling;
            if (ds != 1 && ds != max_ds) {
                log_msg(TRANSCRIBE_LOG_LEVEL_ERROR,
                        "gigaam: stage %zu downsampling %d is not supported (each stage must use 1 or the largest "
                        "factor, %d)",
                        s, ds, max_ds);
                return TRANSCRIBE_ERR_GGUF;
            }
            // One RoPE table serves every stage (modeling_gigaam.py keys the
            // tables by qdim; GigaAM-v4 uses one).
            if (hp.zap_stages[s].qdim != hp.zap_stages[0].qdim) {
                log_msg(TRANSCRIBE_LOG_LEVEL_ERROR, "gigaam: stage %zu qdim %d differs from stage 0 qdim %d", s,
                        hp.zap_stages[s].qdim, hp.zap_stages[0].qdim);
                return TRANSCRIBE_ERR_GGUF;
            }
        }
        hp.zap_max_downsampling = max_ds;
        if (total_layers != hp.enc_n_layers) {
            log_msg(TRANSCRIBE_LOG_LEVEL_ERROR, "gigaam: Zapformer stage layer counts do not match n_layers");
            return TRANSCRIBE_ERR_GGUF;
        }
    }

    if (auto st = read_language_conditioning(gguf, hp); st != TRANSCRIBE_OK) {
        return st;
    }

    if (hp.head_kind == HeadKind::RNNT) {
        if (auto st = read_required_u32_kv(gguf, "stt.gigaam.predictor.hidden", kFamilyTag, hp.pred_hidden);
            st != TRANSCRIBE_OK) {
            return st;
        }
        if (auto st = read_required_u32_kv(gguf, "stt.gigaam.predictor.n_layers", kFamilyTag, hp.pred_n_layers);
            st != TRANSCRIBE_OK) {
            return st;
        }
        if (auto st = read_required_u32_kv(gguf, "stt.gigaam.predictor.vocab", kFamilyTag, hp.pred_vocab);
            st != TRANSCRIBE_OK) {
            return st;
        }
        if (auto st = read_required_u32_kv(gguf, "stt.gigaam.joint.hidden", kFamilyTag, hp.joint_hidden);
            st != TRANSCRIBE_OK) {
            return st;
        }
        if (auto st = read_required_u32_kv(gguf, "stt.gigaam.joint.num_classes", kFamilyTag, hp.joint_n_classes);
            st != TRANSCRIBE_OK) {
            return st;
        }
        if (auto st = read_required_string_kv(gguf, "stt.gigaam.joint.activation", kFamilyTag, hp.joint_activation);
            st != TRANSCRIBE_OK) {
            return st;
        }
        if (auto st = read_optional_int32_kv(gguf, "stt.gigaam.rnnt.max_symbols", kFamilyTag, 10, hp.rnnt_max_symbols);
            st != TRANSCRIBE_OK) {
            return st;
        }
        if (hp.rnnt_max_symbols <= 0) {
            log_msg(TRANSCRIBE_LOG_LEVEL_ERROR, "gigaam: stt.gigaam.rnnt.max_symbols must be positive, got %d",
                    hp.rnnt_max_symbols);
            return TRANSCRIBE_ERR_GGUF;
        }
        if (hp.pred_vocab != hp.joint_n_classes) {
            log_msg(TRANSCRIBE_LOG_LEVEL_ERROR, "gigaam: pred_vocab (%d) != joint_n_classes (%d)", hp.pred_vocab,
                    hp.joint_n_classes);
            return TRANSCRIBE_ERR_GGUF;
        }
    } else {  // CTC
        if (auto st = read_required_u32_kv(gguf, "stt.gigaam.head.feat_in", kFamilyTag, hp.head_feat_in);
            st != TRANSCRIBE_OK) {
            return st;
        }
        if (auto st = read_required_u32_kv(gguf, "stt.gigaam.head.num_classes", kFamilyTag, hp.head_n_classes);
            st != TRANSCRIBE_OK) {
            return st;
        }
        if (hp.head_feat_in != hp.enc_d_model) {
            log_msg(TRANSCRIBE_LOG_LEVEL_ERROR, "gigaam: ctc head.feat_in (%d) != encoder.d_model (%d)",
                    hp.head_feat_in, hp.enc_d_model);
            return TRANSCRIBE_ERR_GGUF;
        }
    }

    // Frontend.
    if (auto st = read_required_string_kv(gguf, "stt.frontend.type", kFamilyTag, hp.fe_type); st != TRANSCRIBE_OK) {
        return st;
    }
    if (auto st = read_required_u32_kv(gguf, "stt.frontend.num_mels", kFamilyTag, hp.fe_num_mels);
        st != TRANSCRIBE_OK) {
        return st;
    }
    // The Zapformer frontend convolves the mel bands as the frequency axis
    // (feat_in of them); a mismatch would only fail inside ggml.
    if (hp.encoder_kind == EncoderKind::Zapformer && hp.enc_feat_in != hp.fe_num_mels) {
        log_msg(TRANSCRIBE_LOG_LEVEL_ERROR,
                "gigaam: stt.gigaam.encoder.feat_in=%d differs from stt.frontend.num_mels=%d", hp.enc_feat_in,
                hp.fe_num_mels);
        return TRANSCRIBE_ERR_GGUF;
    }
    if (auto st = read_required_u32_kv(gguf, "stt.frontend.sample_rate", kFamilyTag, hp.fe_sample_rate);
        st != TRANSCRIBE_OK) {
        return st;
    }
    if (auto st = read_required_u32_kv(gguf, "stt.frontend.n_fft", kFamilyTag, hp.fe_n_fft); st != TRANSCRIBE_OK) {
        return st;
    }
    if (auto st = read_required_u32_kv(gguf, "stt.frontend.win_length", kFamilyTag, hp.fe_win_length);
        st != TRANSCRIBE_OK) {
        return st;
    }
    if (auto st = read_required_u32_kv(gguf, "stt.frontend.hop_length", kFamilyTag, hp.fe_hop_length);
        st != TRANSCRIBE_OK) {
        return st;
    }
    if (auto st = read_required_string_kv(gguf, "stt.frontend.window", kFamilyTag, hp.fe_window); st != TRANSCRIBE_OK) {
        return st;
    }
    if (auto st = read_required_string_kv(gguf, "stt.frontend.normalize", kFamilyTag, hp.fe_normalize);
        st != TRANSCRIBE_OK) {
        return st;
    }
    if (auto st = read_required_f32_kv(gguf, "stt.frontend.dither", kFamilyTag, hp.fe_dither); st != TRANSCRIBE_OK) {
        return st;
    }
    if (auto st = read_required_f32_kv(gguf, "stt.frontend.pre_emphasis", kFamilyTag, hp.fe_pre_emphasis);
        st != TRANSCRIBE_OK) {
        return st;
    }
    if (auto st = read_required_f32_kv(gguf, "stt.frontend.f_min", kFamilyTag, hp.fe_f_min); st != TRANSCRIBE_OK) {
        return st;
    }
    if (auto st = read_required_f32_kv(gguf, "stt.frontend.f_max", kFamilyTag, hp.fe_f_max); st != TRANSCRIBE_OK) {
        return st;
    }
    if (auto st = read_optional_bool_kv(gguf, "stt.frontend.center", kFamilyTag, false, hp.fe_center);
        st != TRANSCRIBE_OK) {
        return st;
    }
    if (auto st = read_required_string_kv(gguf, "stt.frontend.mel_norm", kFamilyTag, hp.fe_mel_norm);
        st != TRANSCRIBE_OK) {
        return st;
    }
    if (auto st = read_required_f32_kv(gguf, "stt.frontend.log_clamp_min", kFamilyTag, hp.fe_log_clamp_min);
        st != TRANSCRIBE_OK) {
        return st;
    }
    if (auto st = read_required_f32_kv(gguf, "stt.frontend.log_clamp_max", kFamilyTag, hp.fe_log_clamp_max);
        st != TRANSCRIBE_OK) {
        return st;
    }

    return TRANSCRIBE_OK;
}

// ---------------------------------------------------------------------------
// Weights catalog
// ---------------------------------------------------------------------------

#define GET_LN(slot, name)                                                                                         \
    do {                                                                                                           \
        ggml_tensor * _t =                                                                                         \
            transcribe::weights::find_tensor(ctx_meta, (name), { GGML_TYPE_F32 }, { hp.enc_d_model }, kFamilyTag); \
        if (_t == nullptr)                                                                                         \
            return TRANSCRIBE_ERR_GGUF;                                                                            \
        (slot) = _t;                                                                                               \
    } while (0)

#define GET_LIN_W(slot, name, in_dim, out_dim)                                                                   \
    do {                                                                                                         \
        ggml_tensor * _t = transcribe::weights::find_tensor(ctx_meta, (name), { TRANSCRIBE_QUANT_LINEAR_TYPES }, \
                                                            { (in_dim), (out_dim) }, kFamilyTag);                \
        if (_t == nullptr)                                                                                       \
            return TRANSCRIBE_ERR_GGUF;                                                                          \
        (slot) = _t;                                                                                             \
    } while (0)

#define GET_LIN_B(slot, name, out_dim)                                                                        \
    do {                                                                                                      \
        ggml_tensor * _t =                                                                                    \
            transcribe::weights::find_tensor(ctx_meta, (name), { GGML_TYPE_F32 }, { (out_dim) }, kFamilyTag); \
        if (_t == nullptr)                                                                                    \
            return TRANSCRIBE_ERR_GGUF;                                                                       \
        (slot) = _t;                                                                                          \
    } while (0)

#define GET_CONV_W(slot, name, k, in_dim, out_dim)                                                             \
    do {                                                                                                       \
        ggml_tensor * _t = transcribe::weights::find_tensor(ctx_meta, (name), { TRANSCRIBE_QUANT_CONV_TYPES }, \
                                                            { (k), (in_dim), (out_dim) }, kFamilyTag);         \
        if (_t == nullptr)                                                                                     \
            return TRANSCRIBE_ERR_GGUF;                                                                        \
        (slot) = _t;                                                                                           \
    } while (0)

#define GET_CONV2D_W(slot, name, kw, kh, in_dim, out_dim)                                                      \
    do {                                                                                                       \
        ggml_tensor * _t = transcribe::weights::find_tensor(ctx_meta, (name), { TRANSCRIBE_QUANT_CONV_TYPES }, \
                                                            { (kw), (kh), (in_dim), (out_dim) }, kFamilyTag);  \
        if (_t == nullptr)                                                                                     \
            return TRANSCRIBE_ERR_GGUF;                                                                        \
        (slot) = _t;                                                                                           \
    } while (0)

#define GET_F32_1D(slot, name, n)                                                                                      \
    do {                                                                                                               \
        ggml_tensor * _t = transcribe::weights::find_tensor(ctx_meta, (name), { GGML_TYPE_F32 }, { (n) }, kFamilyTag); \
        if (_t == nullptr)                                                                                             \
            return TRANSCRIBE_ERR_GGUF;                                                                                \
        (slot) = _t;                                                                                                   \
    } while (0)

#define GET_F32_2D(slot, name, n0, n1)                                                                         \
    do {                                                                                                       \
        ggml_tensor * _t =                                                                                     \
            transcribe::weights::find_tensor(ctx_meta, (name), { GGML_TYPE_F32 }, { (n0), (n1) }, kFamilyTag); \
        if (_t == nullptr)                                                                                     \
            return TRANSCRIBE_ERR_GGUF;                                                                        \
        (slot) = _t;                                                                                           \
    } while (0)

using transcribe::weights::lname;

namespace {

transcribe_status build_block(ggml_context * ctx_meta, const GigaamHParams & hp, int i, GigaamBlock & b) {
    const int d    = hp.enc_d_model;
    const int dff  = hp.enc_d_ff;
    const int dw_k = hp.enc_conv_kernel;

    GET_LN(b.norm_ff1_w, lname("enc.blocks.%d.norm_ff1.weight", i));
    GET_LN(b.norm_ff1_b, lname("enc.blocks.%d.norm_ff1.bias", i));
    GET_LIN_W(b.ff1_lin1_w, lname("enc.blocks.%d.ff1.linear1.weight", i), d, dff);
    GET_LIN_B(b.ff1_lin1_b, lname("enc.blocks.%d.ff1.linear1.bias", i), dff);
    GET_LIN_W(b.ff1_lin2_w, lname("enc.blocks.%d.ff1.linear2.weight", i), dff, d);
    GET_LIN_B(b.ff1_lin2_b, lname("enc.blocks.%d.ff1.linear2.bias", i), d);

    GET_LN(b.norm_conv_w, lname("enc.blocks.%d.norm_conv.weight", i));
    GET_LN(b.norm_conv_b, lname("enc.blocks.%d.norm_conv.bias", i));
    GET_CONV_W(b.conv_pw1_w, lname("enc.blocks.%d.conv.pointwise1.weight", i), 1, d, 2 * d);
    GET_LIN_B(b.conv_pw1_b, lname("enc.blocks.%d.conv.pointwise1.bias", i), 2 * d);
    GET_CONV_W(b.conv_dw_w, lname("enc.blocks.%d.conv.depthwise.weight", i), dw_k, 1, d);
    GET_LIN_B(b.conv_dw_b, lname("enc.blocks.%d.conv.depthwise.bias", i), d);
    GET_LN(b.conv_ln_w, lname("enc.blocks.%d.conv.ln.weight", i));
    GET_LN(b.conv_ln_b, lname("enc.blocks.%d.conv.ln.bias", i));
    GET_CONV_W(b.conv_pw2_w, lname("enc.blocks.%d.conv.pointwise2.weight", i), 1, d, d);
    GET_LIN_B(b.conv_pw2_b, lname("enc.blocks.%d.conv.pointwise2.bias", i), d);

    // Self-attention (rotary, no linear_pos / pos_bias_*).
    GET_LN(b.norm_attn_w, lname("enc.blocks.%d.norm_attn.weight", i));
    GET_LN(b.norm_attn_b, lname("enc.blocks.%d.norm_attn.bias", i));
    GET_LIN_W(b.attn_q_w, lname("enc.blocks.%d.attn.linear_q.weight", i), d, d);
    GET_LIN_B(b.attn_q_b, lname("enc.blocks.%d.attn.linear_q.bias", i), d);
    GET_LIN_W(b.attn_k_w, lname("enc.blocks.%d.attn.linear_k.weight", i), d, d);
    GET_LIN_B(b.attn_k_b, lname("enc.blocks.%d.attn.linear_k.bias", i), d);
    GET_LIN_W(b.attn_v_w, lname("enc.blocks.%d.attn.linear_v.weight", i), d, d);
    GET_LIN_B(b.attn_v_b, lname("enc.blocks.%d.attn.linear_v.bias", i), d);
    GET_LIN_W(b.attn_out_w, lname("enc.blocks.%d.attn.linear_out.weight", i), d, d);
    GET_LIN_B(b.attn_out_b, lname("enc.blocks.%d.attn.linear_out.bias", i), d);

    GET_LN(b.norm_ff2_w, lname("enc.blocks.%d.norm_ff2.weight", i));
    GET_LN(b.norm_ff2_b, lname("enc.blocks.%d.norm_ff2.bias", i));
    GET_LIN_W(b.ff2_lin1_w, lname("enc.blocks.%d.ff2.linear1.weight", i), d, dff);
    GET_LIN_B(b.ff2_lin1_b, lname("enc.blocks.%d.ff2.linear1.bias", i), dff);
    GET_LIN_W(b.ff2_lin2_w, lname("enc.blocks.%d.ff2.linear2.weight", i), dff, d);
    GET_LIN_B(b.ff2_lin2_b, lname("enc.blocks.%d.ff2.linear2.bias", i), d);

    GET_LN(b.norm_out_w, lname("enc.blocks.%d.norm_out.weight", i));
    GET_LN(b.norm_out_b, lname("enc.blocks.%d.norm_out.bias", i));

    return TRANSCRIBE_OK;
}

}  // namespace

transcribe_status build_gigaam_weights(ggml_context * ctx_meta, const GigaamHParams & hp, GigaamWeights & weights) {
    if (ctx_meta == nullptr) {
        return TRANSCRIBE_ERR_INVALID_ARG;
    }

    const int d       = hp.enc_d_model;
    const int feat_in = hp.enc_feat_in;
    const int sub_k   = hp.enc_subs_kernel_size;
    const int n_freq  = hp.fe_n_fft / 2 + 1;

    // Frontend buffers (baked into the GGUF by the converter).
    GET_F32_2D(weights.frontend_mel_filterbank, "frontend.mel_filterbank", n_freq, hp.fe_num_mels);
    GET_F32_1D(weights.frontend_window, "frontend.window", hp.fe_win_length);

    if (hp.encoder_kind == EncoderKind::Conformer) {
        // Pre-encode (2 stride-2 conv1d).
        GET_CONV_W(weights.pre_encode.conv0_w, "enc.pre_encode.conv.0.weight", sub_k, feat_in, d);
        GET_LIN_B(weights.pre_encode.conv0_b, "enc.pre_encode.conv.0.bias", d);
        GET_CONV_W(weights.pre_encode.conv2_w, "enc.pre_encode.conv.2.weight", sub_k, d, d);
        GET_LIN_B(weights.pre_encode.conv2_b, "enc.pre_encode.conv.2.bias", d);

        // Conformer blocks.
        weights.blocks.resize(hp.enc_n_layers);
        for (int i = 0; i < hp.enc_n_layers; ++i) {
            if (auto st = build_block(ctx_meta, hp, i, weights.blocks[i]); st != TRANSCRIBE_OK) {
                return st;
            }
        }
    } else {
        // Zapformer frontend.
        auto &        fe    = weights.zapformer.frontend;
        const int64_t c0    = hp.zap_fe_channels[0];
        const int64_t c1    = hp.zap_fe_channels[1];
        const int64_t c2    = hp.zap_fe_channels[2];
        const int     cn_k  = hp.zap_causal_frontend ? 3 : 7;
        const int     f_out = (((feat_in - 1) / 2) - 1) / 2;
        GET_CONV2D_W(fe.conv0_w, "enc.frontend.conv.0.weight", 3, 3, 1, c0);
        GET_LIN_B(fe.conv0_b, "enc.frontend.conv.0.bias", c0);
        GET_CONV2D_W(fe.conv1_w, "enc.frontend.conv.1.weight", 3, 3, c0, c1);
        GET_LIN_B(fe.conv1_b, "enc.frontend.conv.1.bias", c1);
        GET_CONV2D_W(fe.conv2_w, "enc.frontend.conv.2.weight", 3, 3, c1, c2);
        GET_LIN_B(fe.conv2_b, "enc.frontend.conv.2.bias", c2);

        GET_CONV2D_W(fe.cn_dw_w, "enc.frontend.convnext.conv.dw.weight", cn_k, cn_k, 1, c2);
        GET_LIN_B(fe.cn_dw_b, "enc.frontend.convnext.conv.dw.bias", c2);
        GET_CONV2D_W(fe.cn_pw1_w, "enc.frontend.convnext.conv.pw1.weight", 1, 1, c2, c2 * 3);
        GET_LIN_B(fe.cn_pw1_b, "enc.frontend.convnext.conv.pw1.bias", c2 * 3);
        GET_CONV2D_W(fe.cn_pw2_w, "enc.frontend.convnext.conv.pw2.weight", 1, 1, c2 * 3, c2);
        GET_LIN_B(fe.cn_pw2_b, "enc.frontend.convnext.conv.pw2.bias", c2);

        GET_LIN_W(fe.out_w, "enc.frontend.out.weight", c2 * f_out, d);
        GET_LIN_B(fe.out_b, "enc.frontend.out.bias", d);

        // Zapformer stages.
        int layer_index = 0;
        weights.zapformer.stages.resize(hp.zap_stages.size());
        for (size_t s = 0; s < hp.zap_stages.size(); ++s) {
            const auto &  shp    = hp.zap_stages[s];
            auto &        sw     = weights.zapformer.stages[s];
            const int64_t in_dim = static_cast<int64_t>(shp.downsampling) * d;
            const int64_t sd     = shp.dim;
            const int64_t dff    = sd * shp.ff_mult;
            const int64_t dq     = static_cast<int64_t>(shp.n_heads) * shp.qdim;
            const int64_t dv     = static_cast<int64_t>(shp.n_heads) * shp.vdim;

            char nm[128];
            auto mk = [&](const char * fmt, int l = -1) -> const char * {
                if (l < 0) {
                    std::snprintf(nm, sizeof(nm), fmt, static_cast<int>(s));
                } else {
                    std::snprintf(nm, sizeof(nm), fmt, static_cast<int>(s), l);
                }
                return nm;
            };

            GET_LIN_W(sw.proj_w, mk("enc.stages.%d.proj.weight"), in_dim, sd);
            GET_LIN_W(sw.proj_out_w, mk("enc.stages.%d.proj_out.weight"), sd, in_dim);

            sw.layers.resize(shp.n_layers);
            for (int l = 0; l < shp.n_layers; ++l, ++layer_index) {
                auto & lw = sw.layers[l];
                GET_LIN_W(lw.ff1_in_w, mk("enc.stages.%d.layers.%d.ff1.in.weight", l), sd, dff);
                GET_LIN_B(lw.ff1_in_b, mk("enc.stages.%d.layers.%d.ff1.in.bias", l), dff);
                GET_LIN_W(lw.ff1_out_w, mk("enc.stages.%d.layers.%d.ff1.out.weight", l), dff, sd);
                GET_LIN_B(lw.ff1_out_b, mk("enc.stages.%d.layers.%d.ff1.out.bias", l), sd);

                GET_F32_1D(lw.attn_in_norm_w, mk("enc.stages.%d.layers.%d.attn.in_norm.weight", l), sd);
                GET_LIN_W(lw.attn_qk_in_w, mk("enc.stages.%d.layers.%d.attn.qk_in.weight", l), sd, 2 * dq);
                GET_LIN_B(lw.attn_qk_in_b, mk("enc.stages.%d.layers.%d.attn.qk_in.bias", l), 2 * dq);
                GET_LIN_W(lw.attn_vg_in_w, mk("enc.stages.%d.layers.%d.attn.vg_in.weight", l), sd, 3 * dv);
                GET_LIN_B(lw.attn_vg_in_b, mk("enc.stages.%d.layers.%d.attn.vg_in.bias", l), 3 * dv);
                GET_LIN_W(lw.attn_out_w, mk("enc.stages.%d.layers.%d.attn.out.weight", l), dv, sd);
                GET_LIN_B(lw.attn_out_b, mk("enc.stages.%d.layers.%d.attn.out.bias", l), sd);

                if (shp.conv_kernel > 0) {
                    GET_LIN_W(lw.conv_in_w, mk("enc.stages.%d.layers.%d.conv_in.weight", l), sd, 2 * sd);
                    GET_LIN_B(lw.conv_in_b, mk("enc.stages.%d.layers.%d.conv_in.bias", l), 2 * sd);
                    GET_CONV_W(lw.conv_dw_w, mk("enc.stages.%d.layers.%d.conv.dw.weight", l), shp.conv_kernel, 1, sd);
                    GET_LIN_B(lw.conv_dw_b, mk("enc.stages.%d.layers.%d.conv.dw.bias", l), sd);
                    GET_F32_1D(lw.conv_weighted_mean_w, mk("enc.stages.%d.layers.%d.conv.weighted_mean.weight", l), sd);
                    GET_LIN_W(lw.conv_out_w, mk("enc.stages.%d.layers.%d.conv_out.weight", l), sd, sd);
                    GET_LIN_B(lw.conv_out_b, mk("enc.stages.%d.layers.%d.conv_out.bias", l), sd);

                    GET_LIN_W(lw.ff2_in_w, mk("enc.stages.%d.layers.%d.ff2.in.weight", l), sd, dff);
                    GET_LIN_B(lw.ff2_in_b, mk("enc.stages.%d.layers.%d.ff2.in.bias", l), dff);
                    GET_LIN_W(lw.ff2_out_w, mk("enc.stages.%d.layers.%d.ff2.out.weight", l), dff, sd);
                    GET_LIN_B(lw.ff2_out_b, mk("enc.stages.%d.layers.%d.ff2.out.bias", l), sd);
                }

                GET_F32_1D(lw.out_norm_w, mk("enc.stages.%d.layers.%d.out_norm.weight", l), sd);
                if (std::binary_search(hp.film_layers.begin(), hp.film_layers.end(), layer_index)) {
                    GET_LIN_W(lw.film_w, transcribe::weights::lname("lang.film.%d.weight", layer_index),
                              hp.language_dim, 2 * sd);
                    GET_LIN_B(lw.film_b, transcribe::weights::lname("lang.film.%d.bias", layer_index), 2 * sd);
                }
            }
        }

        if (!hp.language_codes.empty()) {
            auto &        zap    = weights.zapformer;
            const auto *  embed  = ggml_get_tensor(ctx_meta, "lang.embed.weight");
            const auto *  bias   = ggml_get_tensor(ctx_meta, "lang.fusion.0.bias");
            const int64_t hidden = bias != nullptr ? bias->ne[0] : 0;
            if (embed == nullptr || embed->ne[1] <= static_cast<int64_t>(hp.language_codes.size()) || hidden <= 0) {
                log_msg(TRANSCRIBE_LOG_LEVEL_ERROR, "gigaam: missing or incomplete language embedding or fusion bias");
                return TRANSCRIBE_ERR_GGUF;
            }
            GET_F32_2D(zap.language_embed, "lang.embed.weight", hp.language_dim, embed->ne[1]);
            GET_LIN_W(zap.fusion_in_w, "lang.fusion.0.weight", d, hidden);
            GET_LIN_W(zap.fusion_lang_w, "lang.fusion.0.emb.weight", hp.language_dim, hidden);
            GET_LIN_B(zap.fusion_in_b, "lang.fusion.0.bias", hidden);
            GET_LIN_W(zap.fusion_out_w, "lang.fusion.1.weight", hidden, d);
            GET_LIN_B(zap.fusion_out_b, "lang.fusion.1.bias", d);
        } else if (ggml_get_tensor(ctx_meta, "lang.embed.weight") != nullptr) {
            log_msg(TRANSCRIBE_LOG_LEVEL_ERROR, "gigaam: language embedding present without conditioning metadata");
            return TRANSCRIBE_ERR_GGUF;
        }
    }

    // Head.
    if (hp.head_kind == HeadKind::RNNT) {
        // pred.embed.weight is a token-id lookup table consumed by the
        // host RNN-T decoder. The quantizer treats it as a linear-weight
        // tile (TRANSCRIBE_QUANT_LINEAR_TYPES: F32/F16/Q*), so the loader
        // must too. decoder.cpp's readback_f32 dequantizes once at load
        // time via ggml type traits.
        GET_LIN_W(weights.predictor.embed_w, "pred.embed.weight", hp.pred_hidden, hp.pred_vocab);

        weights.predictor.lstm.resize(hp.pred_n_layers);
        for (int i = 0; i < hp.pred_n_layers; ++i) {
            auto & L = weights.predictor.lstm[i];
            // PyTorch nn.LSTM packs 4 gates along the row dim.
            GET_LIN_W(L.Wx, lname("pred.lstm.%d.Wx", i), hp.pred_hidden, 4 * hp.pred_hidden);
            GET_LIN_W(L.Wh, lname("pred.lstm.%d.Wh", i), hp.pred_hidden, 4 * hp.pred_hidden);
            GET_LIN_B(L.b, lname("pred.lstm.%d.bias", i), 4 * hp.pred_hidden);
        }
        GET_LIN_W(weights.joint.enc_w, "joint.enc.weight", d, hp.joint_hidden);
        GET_LIN_B(weights.joint.enc_b, "joint.enc.bias", hp.joint_hidden);
        GET_LIN_W(weights.joint.pred_w, "joint.pred.weight", hp.pred_hidden, hp.joint_hidden);
        GET_LIN_B(weights.joint.pred_b, "joint.pred.bias", hp.joint_hidden);
        GET_LIN_W(weights.joint.out_w, "joint.out.weight", hp.joint_hidden, hp.joint_n_classes);
        GET_LIN_B(weights.joint.out_b, "joint.out.bias", hp.joint_n_classes);
    } else {  // CTC
        GET_CONV_W(weights.ctc_head.weight, "head.ctc.weight", 1, d, hp.head_n_classes);
        GET_LIN_B(weights.ctc_head.bias, "head.ctc.bias", hp.head_n_classes);
    }

    return TRANSCRIBE_OK;
}

}  // namespace transcribe::gigaam
