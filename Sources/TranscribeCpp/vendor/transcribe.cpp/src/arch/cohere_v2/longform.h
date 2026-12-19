// arch/cohere_v2/longform.h - long-form chunking of Cohere Transcribe 2.
//
// INTERNAL to src/arch/cohere_v2/. An exact port of the reference feature
// extractor's energy chunker (models/cohere_asr/feature_extraction_cohere_asr.py,
// CohereAsrFeatureExtractor.__call__ fast path, _split_audio_chunks_energy and
// _find_split_point_energy). Audio up to max_audio_clip_s - overlap_s seconds
// is one piece; longer audio is cut into pieces of at most max_audio_clip_s
// seconds, each cut placed at the quietest energy window in the last
// overlap_s seconds of the piece. Pieces do not overlap; each is transcribed
// independently (own mel normalization, encoder, decoder, alignment) and the
// texts are joined (see model.cpp).

#pragma once

#include <cstddef>
#include <vector>

namespace transcribe::cohere_v2 {

struct ChunkSpan {
    size_t start = 0;  // first sample
    size_t end   = 0;  // one past the last sample
};

struct ChunkerParams {
    int   sample_rate      = 16000;
    float max_audio_clip_s = 35.0f;  // stt.cohere_v2.chunk.max_audio_clip_s
    float overlap_s        = 5.0f;   // stt.cohere_v2.chunk.overlap_s
    int   energy_window    = 1600;   // stt.cohere_v2.chunk.energy_window_samples
};

// True when the reference's fast path applies: duration_s <=
// max(0, max_audio_clip_s - overlap_s) -> the audio is one unchunked piece.
bool fits_single_pass(size_t n_samples, const ChunkerParams & p);

// _split_audio_chunks_energy: the piece boundaries of `pcm` (returns one
// piece when n_samples <= round(max_audio_clip_s * sample_rate)). Called by
// the reference only when fits_single_pass() is false.
std::vector<ChunkSpan> split_audio_chunks_energy(const float * pcm, size_t n_samples, const ChunkerParams & p);

}  // namespace transcribe::cohere_v2
