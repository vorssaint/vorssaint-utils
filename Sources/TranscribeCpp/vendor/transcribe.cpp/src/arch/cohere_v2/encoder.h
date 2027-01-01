// arch/cohere_v2/encoder.h - Cohere Transcribe 2 encoder graph (subsampling,
// Conformer blocks, final norm, encoder->decoder projection) and the two
// word-timestamp heads (CTC head, word boundary head).
//
// INTERNAL to src/arch/cohere_v2/.
//
// Lengths. The frontend emits T_mel = L + 1 frames (the last one zeroed);
// L = n_samples / hop are the valid frames. Like the reference (the processor
// passes all T_mel frames with an attention mask over the first L), the
// encoder runs on all frames: each subsampling conv's output is masked in
// time to the valid length derived from L, T_full = subsample(T_mel) frames
// come out, of which T_valid = subsample(L) = ceil(L / 8) are valid. When
// T_full > T_valid the last frame is a padding frame: masked as an attention
// key in every block and zeroed before the depthwise conv; it still flows
// through everything else and appears in the dumps (T_full rows).

#pragma once

#include "cohere_v2.h"

#include <string>
#include <utility>
#include <vector>

struct ggml_context;
struct ggml_tensor;
struct ggml_cgraph;

namespace transcribe::cohere_v2 {

// Subsampled length after one stride stage: (l + 2p - k) / s + 1.
int subsample_stage(int l, const HParams & hp);
// Subsampled length after all stages.
int subsample_length(int l, const HParams & hp);

struct EncoderConfig {
    int       n_mel_frames = 0;      // T_mel
    int       n_mel_valid  = 0;      // L
    bool      heads        = false;  // CTC + boundary heads
    DumpLevel dump_level   = DumpLevel::None;
    bool      long_form    = false;  // long-form dump set (enc.final, ctc.logits, wbh.logits)
    // Primary backend kind, for the few ops whose fastest ggml form differs
    // by backend (see encoder.cpp). The CPU graph is the reference-dtype
    // parity path; GPU-only forms never run on CPU.
    bool      gpu          = false;
    bool      metal        = false;
    // Pre-encode depthwise convs as ggml's direct op: on GPUs, and on the CPU
    // for quantized files only (BF16 / F16 / F32 keep the im2col form there).
    bool      dw_direct    = false;
};

struct EncoderGraph {
    ggml_cgraph * graph = nullptr;

    // Inputs (host-filled after allocation).
    ggml_tensor *              mel_in    = nullptr;  // [T_mel, n_mels]
    ggml_tensor *              rope_cos  = nullptr;  // [hd, T_full]
    ggml_tensor *              rope_sin  = nullptr;  // [hd, T_full]
    ggml_tensor *              attn_mask = nullptr;  // [T_full, T_full] or null (no padding frame)
    ggml_tensor *              conv_mask = nullptr;  // [1, T_full] or null
    // Subsampling time masks [1, T_stage, 1, 1] (null when the stage has no
    // padded frame) with the stage's valid length.
    std::vector<ggml_tensor *> sub_masks;
    std::vector<int>           sub_valid;

    // Outputs.
    ggml_tensor * enc_dec_out = nullptr;  // [D, T_full]
    ggml_tensor * ctc_logits  = nullptr;  // [n_classes, T_full] (heads)
    ggml_tensor * wbh_logits  = nullptr;  // [2, L] (heads)

    int T_full  = 0;
    int T_valid = 0;

    // Intermediates kept for the debug dump, in dump order.
    std::vector<std::pair<std::string, ggml_tensor *>> dumps;
};

EncoderGraph build_encoder_graph(ggml_context * ctx, const Weights & w, const HParams & hp, const EncoderConfig & cfg);

// RoPE tables with torch's f32 semantics (CohereAsrV2*RotaryEmbedding):
// inv_freq = 1 / theta ** (arange(0, d, 2) / d), freqs = pos * inv_freq,
// emb = cat(freqs, freqs), cos / sin. Row-major [n_pos, d] for positions
// pos0 .. pos0 + n_pos - 1.
void rope_tables(float theta, int d, int pos0, int n_pos, std::vector<float> & cos_out, std::vector<float> & sin_out);

// Fills the encoder graph's host inputs (masks, RoPE). mel is uploaded by the
// caller.
void fill_encoder_inputs(const EncoderGraph & eg,
                         const HParams &      hp,
                         std::vector<float> * cos_keep = nullptr,
                         std::vector<float> * sin_keep = nullptr);

}  // namespace transcribe::cohere_v2
