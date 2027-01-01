// arch/cohere_v2/longform.cpp - the reference energy chunker (see longform.h).

#include "longform.h"

#include <algorithm>
#include <cmath>
#include <limits>

namespace transcribe::cohere_v2 {

namespace {

// Python round() (half to even) of a non-negative double, as an int.
size_t py_round(double v) {
    return static_cast<size_t>(std::nearbyint(v));
}

// CohereAsrFeatureExtractor._find_split_point_energy.
size_t find_split_point_energy(const float * pcm, size_t start_idx, size_t end_idx, size_t window) {
    const size_t seg_len = end_idx - start_idx;
    if (seg_len <= window) {
        return (start_idx + end_idx) / 2;
    }
    float        min_energy   = std::numeric_limits<float>::infinity();
    size_t       quietest_idx = start_idx;
    // for i in range(0, len(segment) - window, window)
    const size_t upper        = seg_len - window;
    for (size_t i = 0; i < upper; i += window) {
        // torch.sqrt(torch.mean(window * window)).item(): f32 products, the
        // mean rounded to f32 (accumulated here in double), sqrt in f32.
        const float * w   = pcm + start_idx + i;
        double        acc = 0.0;
        for (size_t j = 0; j < window; ++j) {
            const float sq = w[j] * w[j];
            acc += static_cast<double>(sq);
        }
        const float mean   = static_cast<float>(acc / static_cast<double>(window));
        const float energy = std::sqrt(mean);
        if (energy < min_energy) {  // strict: ties keep the earliest window
            min_energy   = energy;
            quietest_idx = start_idx + i;
        }
    }
    return quietest_idx;
}

}  // namespace

bool fits_single_pass(size_t n_samples, const ChunkerParams & p) {
    const double duration_s = static_cast<double>(n_samples) / static_cast<double>(p.sample_rate);
    const double threshold  = std::max(0.0, static_cast<double>(p.max_audio_clip_s) - static_cast<double>(p.overlap_s));
    return duration_s <= threshold;
}

std::vector<ChunkSpan> split_audio_chunks_energy(const float * pcm, size_t n_samples, const ChunkerParams & p) {
    const size_t chunk_size =
        std::max<size_t>(1, py_round(static_cast<double>(p.max_audio_clip_s) * static_cast<double>(p.sample_rate)));
    const size_t context =
        std::max<size_t>(1, py_round(static_cast<double>(p.overlap_s) * static_cast<double>(p.sample_rate)));
    const size_t window = static_cast<size_t>(std::max(1, p.energy_window));
    const size_t total  = n_samples;

    std::vector<ChunkSpan> out;
    if (total <= chunk_size) {
        out.push_back({ 0, total });
        return out;
    }
    size_t idx = 0;
    while (idx < total) {
        if (idx + chunk_size >= total) {
            out.push_back({ idx, total });
            break;
        }
        // max(idx, idx + chunk_size - context), without unsigned underflow.
        const size_t search_start = chunk_size > context ? idx + chunk_size - context : idx;
        const size_t search_end   = std::min(idx + chunk_size, total);
        size_t       split        = 0;
        if (search_end <= search_start) {
            split = idx + chunk_size;
        } else {
            split = find_split_point_energy(pcm, search_start, search_end, window);
        }
        split = std::max(idx + 1, std::min(split, total));
        out.push_back({ idx, split });
        idx = split;
    }
    // [waveform[s:e] for s, e in chunks_meta if e > s]
    out.erase(std::remove_if(out.begin(), out.end(), [](const ChunkSpan & c) { return c.end <= c.start; }), out.end());
    return out;
}

}  // namespace transcribe::cohere_v2
