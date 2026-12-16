// arch/cohere_v2/align.h - word timestamps of Cohere Transcribe 2.
//
// INTERNAL to src/arch/cohere_v2/. Host-side port of the reference
// `CohereAsrV2Processor.align_word_timestamps(..., timestamp_mode=
// "boundary_head")` (Transformers, processing_cohere_asr_v2.py) for ONE
// row (one recording, or one chunk of long audio):
//
//   1. log_softmax (f32) of the CTC head's logits on the first
//      ceil(n_mel_valid / subsampling_factor) frames;
//   2. torchaudio.functional.forced_align (CTC Viterbi, its tie rules) of the
//      words' CTC labels, then torchaudio.functional.merge_tokens;
//   3. each word's span = its first label's start .. its last label's end
//      (CTC frames, 80 ms); words without labels are dropped;
//   4. anchors = span * subsampling_factor; log-sigmoid (f32, as torch) of the
//      boundary head's logits on the n_mel_valid frames, cast to f64, with the
//      last frame's scores repeated once (a word may end past the last frame);
//   5. `_place_word_boundaries` (window, penalty, min duration; its exact tie
//      rules) places every start/end on the 10 ms spectrogram frames.
//
// Error semantics follow the reference: pieces outside the CTC vocabulary, too
// few frames for the labels (len(labels) + adjacent repeats), or an infeasible
// placement give an error and NO words for the row.
//
// The CTC model (vocabulary, token -> label map) and the text side (word
// grouping, normalization, re-tokenization) live in text.h; this file is pure
// numerics on given labels.

#pragma once

#include <cstddef>
#include <cstdint>
#include <string>
#include <utility>
#include <vector>

namespace transcribe::cohere_v2 {

// One word of a transcript with its CTC labels (the reference
// `_map_to_ctc_labels` output). `labels` is empty for punctuation-only words.
struct CtcWord {
    std::string          text;
    std::vector<int32_t> labels;
};

struct AlignParams {
    int    subsampling_factor  = 8;     // spectrogram frames per CTC frame
    int    window_frames       = 48;    // processor.word_boundary_window_frames
    double penalty             = 0.05;  // processor.word_boundary_penalty (Python float, f64)
    int    min_duration_frames = 6;     // processor.word_boundary_min_duration_frames
};

// A timed word: [start_frame, end_frame) on the 10 ms spectrogram frames of
// its row (no chunk offset). Seconds = frame * hop / sample_rate.
struct AlignedWord {
    std::string text;
    int         start_frame = 0;
    int         end_frame   = 0;
};

// One run of identical non-blank labels on the forced-alignment path
// (torchaudio.functional.merge_tokens TokenSpan without its score): CTC
// frames [start, end).
struct CtcSpan {
    int32_t label = 0;
    int     start = 0;
    int     end   = 0;
};

struct AlignOutput {
    std::vector<AlignedWord> words;
    // Empty = no error. Otherwise why words are missing (reference wording
    // is not reproduced; only presence matters).
    std::string              error;

    // Debug intermediates (validation dumps): forced-alignment path and
    // per-frame log-probs on the CTC frames used (ctc.align.labels /
    // ctc.align.scores), empty when the alignment did not run.
    std::vector<int32_t>             frame_labels;
    std::vector<float>               frame_scores;
    // Debug: merge_tokens spans of the path (one per label) and the anchors
    // (spectrogram frames) of the timed words, empty when the alignment did
    // not run. The placed boundaries are `words`.
    std::vector<CtcSpan>             token_spans;
    std::vector<std::pair<int, int>> anchors;
};

// Aligns one row.
//
//   words / label_error: from TextProcessor::map_to_ctc_labels; label_error
//     true = some piece is outside the CTC vocabulary (reference: error, no
//     words).
//   ctc_logits: raw CTC head logits, row-major [n_ctc_frames_total, n_classes]
//     (f32). Only the first ceil(n_mel_valid / subsampling_factor) frames are
//     used (the head may carry one masked padding frame at the end).
//   blank_id: the CTC blank class (n_classes - 1).
//   wbh_logits: raw boundary-head logits, row-major [n_mel_valid, 2]
//     (start, end), f32.
//   n_mel_valid: valid spectrogram frames of the row (n_samples / hop).
AlignOutput align_row(const std::vector<CtcWord> & words,
                      bool                         label_error,
                      const float *                ctc_logits,
                      int                          n_ctc_frames_total,
                      int                          n_classes,
                      int                          blank_id,
                      const float *                wbh_logits,
                      int                          n_mel_valid,
                      const AlignParams &          params);

// Building blocks of align_row, exposed for the differential tests
// (tests/cohere_v2_align_check.cpp). Same arithmetic as align_row.
namespace detail {

// torch CPU `x.float().log_softmax(-1)` of `rows` rows of `cols` floats:
// (x - max) - log(sum(exp(x - max))), f32.
void log_softmax_rows(const float * x, int rows, int cols, float * out);

// torch CPU `torch.nn.functional.logsigmoid` (f32):
// min(x, 0) - log1p(exp(-|x|)).
void log_sigmoid(const float * x, size_t n, float * out);

// SLEEF's single-precision u10 exp / log / log1p (Sleef_expf4_u10 etc.), the
// functions torch's vectorized CPU kernels call on aarch64; scalar ports,
// bit-identical to torch.exp / torch.log / torch.log1p there.
float sleef_expf(float x);
float sleef_logf(float x);
float sleef_log1pf(float x);

// torchaudio.functional.forced_align(log_probs[None], targets[None],
// blank=blank) of one row of log-probs [T, C] (f32): path[t] = the label of
// frame t. Returns false (path cleared) where torchaudio raises: no targets,
// a target equal to the blank or outside [0, C), or T < L + adjacent
// repeats.
bool forced_align(const float *          log_probs,
                  int                    T,
                  int                    C,
                  const int32_t *        targets,
                  int                    L,
                  int                    blank,
                  std::vector<int32_t> & path);

// torchaudio.functional.merge_tokens(path, scores, blank) without scores.
std::vector<CtcSpan> merge_tokens(const int32_t * path, int T, int blank);

// processing_cohere_asr_v2._place_word_boundaries (numpy, f64) on
// n_positions scores; anchors = (start, end) per word. Returns false where
// the reference returns None; out = (start, end) per word.
bool place_word_boundaries(const double *                           start_scores,
                           const double *                           end_scores,
                           int                                      n_positions,
                           const std::vector<std::pair<int, int>> & anchors,
                           int                                      window,
                           double                                   penalty,
                           int                                      min_duration,
                           std::vector<std::pair<int, int>> &       out);

}  // namespace detail

}  // namespace transcribe::cohere_v2
