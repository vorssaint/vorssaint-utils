// arch/cohere_v2/align.cpp - word timestamps of Cohere Transcribe 2.
//
// Host-side port of `CohereAsrV2Processor.align_word_timestamps(...,
// timestamp_mode="boundary_head")` for one row; see align.h. Every step keeps
// the reference's arithmetic type and order (f32 where torch computes in f32,
// f64 where numpy does) and its tie rules, so the forced-alignment path and the
// placed boundaries are bit-identical to the reference on identical logits.
//
// torch's CPU kernels evaluate exp / log / log1p with SLEEF (Sleef_*f4_u10 on
// aarch64 NEON, the FMA build), whose results differ from the C library's in
// the last bit for a few percent of inputs; the boundary scores feed an exact
// argmax, so the SLEEF algorithms are ported below (scalar, explicit fma).
// Every other product is rounded on its own: no floating-point contraction.

#include "align.h"

#include <algorithm>
#include <cmath>
#include <cstddef>
#include <cstdint>
#include <cstring>
#include <limits>
#include <string>
#include <utility>
#include <vector>

#if defined(__clang__)
#    pragma clang fp contract(off)
#endif

namespace transcribe::cohere_v2 {

namespace {

// torch CPU on aarch64 (the reference machine): Vectorized<float> is one NEON
// register of 4 lanes (ATen/cpu/vec/vec128). The log-softmax sum of
// exponentials is accumulated lane-wise in that layout.
constexpr int kTorchLanes = 4;

// _place_word_boundaries' sentinel.
constexpr double kUnreachable = -1e18;

// --- SLEEF single-precision u10 functions (scalar ports of the vector code) --

inline float bits_to_float(int32_t i) {
    float f;
    std::memcpy(&f, &i, sizeof(f));
    return f;
}

inline int32_t float_to_bits(float f) {
    int32_t i;
    std::memcpy(&i, &f, sizeof(i));
    return i;
}

// vpow2i_vf_vi2: 2^q for q in the normal exponent range.
inline float pow2i(int32_t q) {
    return bits_to_float(static_cast<int32_t>(static_cast<uint32_t>(q + 0x7f) << 23));
}

// vldexp2_vf_vf_vi2: d * 2^e in two steps.
inline float ldexp2k(float d, int32_t e) {
    return (d * pow2i(e >> 1)) * pow2i(e - (e >> 1));
}

// vldexp3_vf_vf_vi2: adds q to the exponent field.
inline float ldexp3k(float d, int32_t q) {
    return bits_to_float(
        static_cast<int32_t>(static_cast<uint32_t>(float_to_bits(d)) + (static_cast<uint32_t>(q) << 23)));
}

// vilogb2k_vi2_vf: the unbiased exponent field (normal inputs).
inline int32_t ilogb2k(float d) {
    return ((float_to_bits(d) >> 23) & 0xff) - 0x7f;
}

// Double-float (head + tail) helpers of SLEEF's df.h, FMA variants.
struct Float2 {
    float x;
    float y;
};

inline Float2 df_add_ff(float x, float y) {
    const float s = x + y;
    return { s, (x - s) + y };
}

inline Float2 df_add2_ff(float x, float y) {
    const float s = x + y;
    const float v = s - x;
    return { s, (x - (s - v)) + (y - v) };
}

inline Float2 df_add_f2f2(Float2 x, Float2 y) {
    const float s = x.x + y.x;
    return { s, (((x.x - s) + y.x) + x.y) + y.y };
}

inline Float2 df_add_f2f(Float2 x, float y) {
    const float s = x.x + y;
    return { s, ((x.x - s) + y) + x.y };
}

inline Float2 df_scale(Float2 d, float s) {
    return { d.x * s, d.y * s };
}

inline Float2 df_mul_f2f(Float2 x, float y) {
    const float s = x.x * y;
    return { s, std::fma(x.y, y, std::fma(x.x, y, -s)) };
}

inline Float2 df_div(Float2 n, Float2 d) {
    const float t = 1.0f / d.x;
    const float s = n.x * t;
    const float u = std::fma(t, n.x, -s);
    const float v = std::fma(-d.y, t, std::fma(-d.x, t, 1.0f));
    return { s, std::fma(s, v, std::fma(n.y, t, u)) };
}

constexpr float kFltMin   = 1.17549435e-38f;
constexpr float kScale64  = 18446744073709551616.0f;  // 2^64
constexpr float kLn2Hi    = 0.69314718246459960938f;
constexpr float kLn2Lo    = -1.904654323148236017e-09f;
constexpr float kLogPolyA = 0.3027294874e+0f;
constexpr float kLogPolyB = 0.3996108174e+0f;
constexpr float kLogPolyC = 0.6666694880e+0f;

// The shared tail of xlogf_u1 / xlog1pf: s + 2x + x^3 * poly(x^2).
inline float sleef_log_tail(Float2 s, Float2 x) {
    const float x2 = x.x * x.x;
    float       t  = kLogPolyA;
    t              = std::fma(t, x2, kLogPolyB);
    t              = std::fma(t, x2, kLogPolyC);
    s              = df_add_f2f2(s, df_scale(x, 2.0f));
    const float x3 = x2 * x.x;
    s              = df_add_f2f(s, x3 * t);
    return s.x + s.y;
}

}  // namespace

namespace detail {

// xexpf (Sleef_expf4_u10). Its final selects (0 below -104, inf above 100,
// NaN) come first here, which also keeps the int conversion in range.
float sleef_expf(float d) {
    if (std::isnan(d)) {
        return d;
    }
    if (d < -104.0f) {
        return 0.0f;
    }
    if (100.0f < d) {
        return std::numeric_limits<float>::infinity();
    }
    const float   r_ln2 = 1.442695040888963407359924681001892137426645954152985934135449406931f;
    const float   l2u   = 0.693145751953125f;
    const float   l2l   = 1.428606765330187045e-06f;
    const int32_t q     = static_cast<int32_t>(std::nearbyint(d * r_ln2));
    const float   qf    = static_cast<float>(q);
    float         s     = std::fma(qf, -l2u, d);
    s                   = std::fma(qf, -l2l, s);
    float u             = 0.000198527617612853646278381f;
    u                   = std::fma(u, s, 0.00139304355252534151077271f);
    u                   = std::fma(u, s, 0.00833336077630519866943359f);
    u                   = std::fma(u, s, 0.0416664853692054748535156f);
    u                   = std::fma(u, s, 0.166666671633720397949219f);
    u                   = std::fma(u, s, 0.5f);
    const float s2      = s * s;
    u                   = 1.0f + std::fma(s2, u, s);
    return ldexp2k(u, q);
}

// xlogf_u1 (Sleef_logf4_u10).
float sleef_logf(float d) {
    const bool  tiny = d < kFltMin;
    float       dd   = tiny ? d * kScale64 : d;
    int32_t     e    = ilogb2k(dd * (1.0f / 0.75f));
    const float m    = ldexp3k(dd, -e);
    if (tiny) {
        e -= 64;
    }
    const Float2 s = df_mul_f2f({ kLn2Hi, kLn2Lo }, static_cast<float>(e));
    const Float2 x = df_div(df_add2_ff(-1.0f, m), df_add2_ff(1.0f, m));
    float        r = sleef_log_tail(s, x);
    if (std::isinf(d) && d > 0.0f) {
        r = std::numeric_limits<float>::infinity();
    }
    if (d < 0.0f || std::isnan(d)) {
        r = std::numeric_limits<float>::quiet_NaN();
    }
    if (d == 0.0f) {
        r = -std::numeric_limits<float>::infinity();
    }
    return r;
}

// xlog1pf (Sleef_log1pf4_u10).
float sleef_log1pf(float d) {
    float      dp1  = d + 1.0f;
    const bool tiny = dp1 < kFltMin;
    if (tiny) {
        dp1 = dp1 * kScale64;
    }
    int32_t     e = ilogb2k(dp1 * (1.0f / 0.75f));
    const float t = ldexp3k(1.0f, -e);
    const float m = std::fma(d, t, t - 1.0f);
    if (tiny) {
        e -= 64;
    }
    const Float2 s = df_mul_f2f({ kLn2Hi, kLn2Lo }, static_cast<float>(e));
    const Float2 x = df_div({ m, 0.0f }, df_add_ff(2.0f, m));
    float        r = sleef_log_tail(s, x);
    // Above LOG1PF_BOUND the core approximation is not used: log(d).
    if (!(d <= 1e+38f)) {
        r = sleef_logf(d);
    }
    if (-1.0f > d || std::isnan(d)) {
        r = std::numeric_limits<float>::quiet_NaN();
    }
    if (d == -1.0f) {
        r = -std::numeric_limits<float>::infinity();
    }
    if (d == 0.0f && std::signbit(d)) {
        r = -0.0f;
    }
    return r;
}

}  // namespace detail

namespace {

using detail::sleef_expf;
using detail::sleef_log1pf;
using detail::sleef_logf;

// exp(x - max) of the log-softmax sum. SLEEF's expf is exactly 0 below -104,
// so those terms (almost every class of a peaked CTC frame) are skipped.
inline float exp_term(float x, float m) {
    const float d = x - m;
    return d < -104.0f ? 0.0f : sleef_expf(d);
}

struct RowStats {
    float max    = 0.0f;
    float logsum = 0.0f;
};

// The per-row reductions of torch's `_vec_log_softmax_lastdim` (f32):
// max = vec::reduce_all(maximum) (exact in any order), sum =
// vec::map_reduce_all(exp(x - max), +): per-lane sums over the full vectors,
// the tail added into its first lanes, then the aarch64 lane reduction
// (l0 + l2) + (l1 + l3); fewer than 4 values are summed in order. Then
// log(sum). The log-probs are (x - max) - log(sum), in that order.
RowStats log_softmax_stats(const float * x, int n) {
    RowStats    st;
    // Four running maxima (exact in any order); they also let the compiler
    // vectorize.
    const float neg_inf         = -std::numeric_limits<float>::infinity();
    float       mx[kTorchLanes] = { neg_inf, neg_inf, neg_inf, neg_inf };
    int         i               = 0;
    for (; i + kTorchLanes <= n; i += kTorchLanes) {
        for (int k = 0; k < kTorchLanes; ++k) {
            mx[k] = x[i + k] > mx[k] ? x[i + k] : mx[k];
        }
    }
    for (; i < n; ++i) {
        mx[0] = x[i] > mx[0] ? x[i] : mx[0];
    }
    const float m   = std::max(std::max(mx[0], mx[1]), std::max(mx[2], mx[3]));
    float       sum = 0.0f;
    if (n < kTorchLanes) {
        for (int j = 0; j < n; ++j) {
            const float e = exp_term(x[j], m);
            sum           = j == 0 ? e : sum + e;
        }
    } else {
        float acc[kTorchLanes];
        for (int k = 0; k < kTorchLanes; ++k) {
            acc[k] = exp_term(x[k], m);
        }
        const int full = n - n % kTorchLanes;
        int       d    = kTorchLanes;
        for (; d < full; d += kTorchLanes) {
            // Four zero terms leave the lanes unchanged (acc + 0 == acc).
            if (x[d] - m < -104.0f && x[d + 1] - m < -104.0f && x[d + 2] - m < -104.0f && x[d + 3] - m < -104.0f) {
                continue;
            }
            for (int k = 0; k < kTorchLanes; ++k) {
                acc[k] = acc[k] + exp_term(x[d + k], m);
            }
        }
        for (int k = 0; d + k < n; ++k) {
            acc[k] = acc[k] + exp_term(x[d + k], m);
        }
        sum = (acc[0] + acc[2]) + (acc[1] + acc[3]);
    }
    st.max    = m;
    st.logsum = sleef_logf(sum);
    return st;
}

inline float log_softmax_value(float x, const RowStats & st) {
    return (x - st.max) - st.logsum;
}

// torch's log_sigmoid_cpu_kernel (f32): min(x, 0) - log1p(exp(-|x|)).
inline float log_sigmoid_value(float x) {
    const float lo = std::min(x, 0.0f);
    const float e  = sleef_expf(-std::fabs(x));
    return lo - sleef_log1pf(e);
}

// penalty * distance, never fused into the following subtraction (numpy
// rounds the product, then subtracts): the volatile store keeps any
// floating-point contraction mode from forming an FMA.
inline double rounded_product(double a, double b) {
    volatile double p = a * b;
    return p;
}

// torchaudio's CPU forced_align (forced_align_impl): CTC Viterbi in the log
// domain over the 2L+1 extended labels (blank, l0, blank, l1, ..., blank), in
// the log-probs' dtype (f32), with the start/end pruning windows, its candidate
// order (skip > advance > stay, strict comparisons, ties to the shorter move)
// and the final choice of the last label over the trailing blank only when
// strictly better. `logp(t, c)` gives the log-prob of class c at frame t.
template <typename LogProb>
bool forced_align_impl(const LogProb &        logp,
                       int                    T,
                       int                    C,
                       const int32_t *        targets,
                       int                    L,
                       int                    blank,
                       std::vector<int32_t> & path) {
    path.clear();
    // torchaudio raises: no targets (torch.max of an empty tensor), a blank
    // target, a target >= C, or T < L + R (TORCH_CHECK).
    if (T <= 0 || L <= 0 || blank < 0 || blank >= C || targets == nullptr) {
        return false;
    }
    for (int i = 0; i < L; ++i) {
        if (targets[i] < 0 || targets[i] >= C || targets[i] == blank) {
            return false;
        }
    }
    int R = 0;
    for (int i = 1; i < L; ++i) {
        if (targets[i] == targets[i - 1]) {
            ++R;
        }
    }
    if (T < L + R) {
        return false;
    }

    const int   S       = 2 * L + 1;
    const float neg_inf = -std::numeric_limits<float>::infinity();
    auto        label   = [&](int i) -> int32_t {
        return (i % 2 == 0) ? static_cast<int32_t>(blank) : targets[i / 2];
    };

    std::vector<float>  alphas(2 * static_cast<size_t>(S), neg_inf);
    std::vector<int8_t> back(static_cast<size_t>(T) * S, static_cast<int8_t>(-1));

    // The windows: a state below `start` can no longer reach the end in the
    // frames left, a state at or above `end` cannot be reached yet. With
    // T >= L + R every read below stays inside targets[0, L): start reaches
    // 2L - 1 and end reaches S exactly on their last step.
    int start = (T - (L + R) > 0) ? 0 : 1;
    int end   = (S == 1) ? 1 : 2;
    for (int i = start; i < end; ++i) {
        alphas[i] = logp(0, label(i));
    }
    for (int t = 1; t < T; ++t) {
        if (T - t <= L + R) {
            if ((start % 2 == 1) && start / 2 + 1 < L && targets[start / 2] != targets[start / 2 + 1]) {
                start = start + 1;
            }
            start = start + 1;
        }
        if (t <= L + R) {
            if (end % 2 == 0 && end < 2 * L && targets[end / 2 - 1] != targets[end / 2]) {
                end = end + 1;
            }
            end = end + 1;
        }
        if (start >= S || end > S) {
            return false;  // unreachable for T >= L + R
        }
        float *       cur       = &alphas[static_cast<size_t>(t % 2) * S];
        const float * prev      = &alphas[static_cast<size_t>((t - 1) % 2) * S];
        int8_t *      bp        = &back[static_cast<size_t>(t) * S];
        int           startloop = start;
        std::fill(cur, cur + S, neg_inf);
        if (start == 0) {
            cur[0] = prev[0] + logp(t, blank);
            bp[0]  = 0;
            startloop += 1;
        }
        for (int i = startloop; i < end; ++i) {
            const float x0 = prev[i];
            const float x1 = prev[i - 1];
            float       x2 = neg_inf;
            // Skipping the blank before a label is allowed unless the label
            // repeats the previous one (i != 1 keeps targets[i / 2 - 1] valid).
            if (i % 2 != 0 && i != 1 && targets[i / 2] != targets[i / 2 - 1]) {
                x2 = prev[i - 2];
            }
            float result;
            if (x2 > x1 && x2 > x0) {
                result = x2;
                bp[i]  = 2;
            } else if (x1 > x0 && x1 > x2) {
                result = x1;
                bp[i]  = 1;
            } else {
                result = x0;
                bp[i]  = 0;
            }
            cur[i] = result + logp(t, label(i));
        }
    }

    const float * last = &alphas[static_cast<size_t>((T - 1) % 2) * S];
    int           ltr  = last[S - 1] > last[S - 2] ? S - 1 : S - 2;
    path.assign(static_cast<size_t>(T), 0);
    for (int t = T - 1; t >= 0; --t) {
        if (ltr < 0 || ltr >= S) {
            path.clear();
            return false;  // only with non-finite log-probs
        }
        path[t] = label(ltr);
        ltr -= back[static_cast<size_t>(t) * S + ltr];
    }
    return true;
}

}  // namespace

namespace detail {

void log_softmax_rows(const float * x, int rows, int cols, float * out) {
    for (int r = 0; r < rows; ++r) {
        const float *  row = x + static_cast<size_t>(r) * cols;
        float *        o   = out + static_cast<size_t>(r) * cols;
        const RowStats st  = log_softmax_stats(row, cols);
        for (int c = 0; c < cols; ++c) {
            o[c] = log_softmax_value(row[c], st);
        }
    }
}

void log_sigmoid(const float * x, size_t n, float * out) {
    for (size_t i = 0; i < n; ++i) {
        out[i] = log_sigmoid_value(x[i]);
    }
}

bool forced_align(const float *          log_probs,
                  int                    T,
                  int                    C,
                  const int32_t *        targets,
                  int                    L,
                  int                    blank,
                  std::vector<int32_t> & path) {
    auto logp = [&](int t, int c) -> float {
        return log_probs[static_cast<size_t>(t) * C + c];
    };
    return forced_align_impl(logp, T, C, targets, L, blank, path);
}

std::vector<CtcSpan> merge_tokens(const int32_t * path, int T, int blank) {
    // Spans between the positions where the label changes; blank runs dropped.
    std::vector<CtcSpan> spans;
    int                  t = 0;
    while (t < T) {
        const int s = t;
        while (t < T && path[t] == path[s]) {
            ++t;
        }
        if (path[s] != blank) {
            CtcSpan span;
            span.label = path[s];
            span.start = s;
            span.end   = t;
            spans.push_back(span);
        }
    }
    return spans;
}

bool place_word_boundaries(const double *                           start_scores,
                           const double *                           end_scores,
                           int                                      n_positions,
                           const std::vector<std::pair<int, int>> & anchors,
                           int                                      window,
                           double                                   penalty,
                           int                                      min_duration,
                           std::vector<std::pair<int, int>> &       out) {
    out.clear();
    if (anchors.empty()) {
        return true;
    }
    const int n_boundaries = 2 * static_cast<int>(anchors.size());

    // Backpointers of boundary b > 0: the previous boundary's window start and,
    // per position of b's window, the index (in the previous window) of the
    // previous boundary's best position.
    std::vector<int>              back_start(static_cast<size_t>(n_boundaries), 0);
    std::vector<std::vector<int>> back_index(static_cast<size_t>(n_boundaries));

    int                 previous_start = 0;
    bool                first          = true;
    std::vector<double> previous_values;
    std::vector<double> previous_best;
    std::vector<int>    previous_best_index;
    std::vector<double> values;

    for (int boundary = 0; boundary < n_boundaries; ++boundary) {
        const std::pair<int, int> & a      = anchors[static_cast<size_t>(boundary / 2)];
        const int64_t               anchor = boundary % 2 == 0 ? a.first : a.second;
        // int(max(0, floor(anchor - window))), int(min(n - 1, ceil(anchor + window)))
        const int64_t               low    = std::max<int64_t>(0, anchor - window);
        const int64_t               high   = std::min<int64_t>(static_cast<int64_t>(n_positions) - 1, anchor + window);
        if (low > high) {
            return false;
        }
        const int      len    = static_cast<int>(high - low + 1);
        const double * scores = boundary % 2 == 0 ? start_scores : end_scores;

        values.assign(static_cast<size_t>(len), 0.0);
        for (int k = 0; k < len; ++k) {
            const int64_t position = low + k;
            const int64_t distance = position >= anchor ? position - anchor : anchor - position;
            // scores[pos] - penalty * |pos - anchor| (f64; product rounded first)
            values[k]              = scores[position] - rounded_product(penalty, static_cast<double>(distance));
        }
        if (!first) {
            // An end comes at least `min_duration` frames after its start, a
            // start no earlier than the previous end.
            const int64_t gap = boundary % 2 == 1 ? min_duration : 0;
            const int64_t prev_last =
                static_cast<int64_t>(previous_start) + static_cast<int64_t>(previous_values.size()) - 1;
            std::vector<int> & index = back_index[static_cast<size_t>(boundary)];
            index.assign(static_cast<size_t>(len), 0);
            for (int k = 0; k < len; ++k) {
                const int64_t position  = low + k;
                const int64_t latest    = std::min<int64_t>(position - gap, prev_last) - previous_start;
                const bool    reachable = latest >= 0;
                const size_t  li        = static_cast<size_t>(std::max<int64_t>(latest, 0));
                const double  best      = reachable ? previous_best[li] : kUnreachable;
                values[k]               = best > kUnreachable / 2 ? values[k] + best : kUnreachable;
                index[k]                = reachable ? previous_best_index[li] : 0;
            }
            back_start[static_cast<size_t>(boundary)] = previous_start;
        }
        double vmax = values[0];
        for (int k = 1; k < len; ++k) {
            vmax = std::max(vmax, values[k]);
        }
        if (vmax < kUnreachable / 2) {
            return false;
        }
        previous_start = static_cast<int>(low);
        previous_values.swap(values);
        first = false;
        // Running maximum, and among equal running maxima the latest position.
        previous_best.assign(static_cast<size_t>(len), 0.0);
        previous_best_index.assign(static_cast<size_t>(len), 0);
        double run       = previous_values[0];
        int    run_index = 0;
        for (int k = 0; k < len; ++k) {
            run = std::max(run, previous_values[k]);
            if (previous_values[k] >= run) {
                run_index = std::max(run_index, k);
            }
            previous_best[k]       = run;
            previous_best_index[k] = run_index;
        }
    }

    // np.argmax: the first maximum.
    int arg = 0;
    for (int k = 1; k < static_cast<int>(previous_values.size()); ++k) {
        if (previous_values[k] > previous_values[arg]) {
            arg = k;
        }
    }
    std::vector<int> path(static_cast<size_t>(n_boundaries), 0);
    int              position     = previous_start + arg;
    int              window_start = previous_start;
    path[n_boundaries - 1]        = position;
    for (int boundary = n_boundaries - 1; boundary > 0; --boundary) {
        const int start = back_start[static_cast<size_t>(boundary)];
        position     = start + back_index[static_cast<size_t>(boundary)][static_cast<size_t>(position - window_start)];
        window_start = start;
        path[boundary - 1] = position;
    }
    out.reserve(anchors.size());
    for (size_t w = 0; w < anchors.size(); ++w) {
        out.emplace_back(path[2 * w], path[2 * w + 1]);
    }
    return true;
}

}  // namespace detail

AlignOutput align_row(const std::vector<CtcWord> & words,
                      bool                         label_error,
                      const float *                ctc_logits,
                      int                          n_ctc_frames_total,
                      int                          n_classes,
                      int                          blank_id,
                      const float *                wbh_logits,
                      int                          n_mel_valid,
                      const AlignParams &          params) {
    AlignOutput out;

    std::vector<int32_t> labels;
    for (const CtcWord & w : words) {
        labels.insert(labels.end(), w.labels.begin(), w.labels.end());
    }
    const int L = static_cast<int>(labels.size());
    int       R = 0;
    for (int i = 1; i < L; ++i) {
        if (labels[i] == labels[i - 1]) {
            ++R;
        }
    }
    const int sub = params.subsampling_factor;
    if (sub <= 0 || n_mel_valid < 0) {
        out.error = "invalid alignment parameters";
        return out;
    }
    // num_frames = -(-length // subsampling_factor)
    const int n_frames = (n_mel_valid + sub - 1) / sub;

    if (label_error) {
        out.error = "pieces outside the CTC vocabulary";
        return out;
    }
    if (n_frames < std::max(1, L + R)) {
        out.error = std::to_string(n_frames) + " frames are too few for " + std::to_string(L) + " CTC labels with " +
                    std::to_string(R) + " adjacent repeats";
        return out;
    }
    if (L == 0) {
        return out;
    }
    if (ctc_logits == nullptr || wbh_logits == nullptr || n_frames > n_ctc_frames_total || n_classes <= 0 ||
        blank_id < 0 || blank_id >= n_classes) {
        out.error = "invalid alignment inputs";
        return out;
    }

    // 1. log_softmax (f32) of the first n_frames CTC frames: per-row max and
    //    log-sum, values computed on demand.
    std::vector<RowStats> stats(static_cast<size_t>(n_frames));
    for (int t = 0; t < n_frames; ++t) {
        stats[t] = log_softmax_stats(ctc_logits + static_cast<size_t>(t) * n_classes, n_classes);
    }
    auto logp = [&](int t, int c) -> float {
        return log_softmax_value(ctc_logits[static_cast<size_t>(t) * n_classes + c], stats[t]);
    };

    // 2. forced alignment and merge_tokens.
    std::vector<int32_t> path;
    if (!forced_align_impl(logp, n_frames, n_classes, labels.data(), L, blank_id, path)) {
        out.error = "forced alignment failed";
        return out;
    }
    out.frame_labels = path;
    out.frame_scores.resize(path.size());
    for (int t = 0; t < n_frames; ++t) {
        out.frame_scores[t] = logp(t, path[t]);
    }
    out.token_spans = detail::merge_tokens(path.data(), n_frames, blank_id);

    // 3. each word's span: its first label's start .. its last label's end.
    std::vector<const CtcWord *> timed;
    size_t                       next_span = 0;
    for (const CtcWord & w : words) {
        if (w.labels.empty()) {
            continue;
        }
        if (next_span + w.labels.size() > out.token_spans.size()) {
            out.error = "forced alignment gave fewer spans than labels";
            return out;
        }
        const CtcSpan & first = out.token_spans[next_span];
        const CtcSpan & last  = out.token_spans[next_span + w.labels.size() - 1];
        next_span += w.labels.size();
        timed.push_back(&w);
        out.anchors.emplace_back(first.start * sub, last.end * sub);
    }

    // 4. log-sigmoid (f32) of the boundary logits, cast to f64, the last frame
    //    repeated once.
    const int           n_positions = n_mel_valid + 1;
    std::vector<double> start_scores(static_cast<size_t>(n_positions));
    std::vector<double> end_scores(static_cast<size_t>(n_positions));
    for (int f = 0; f < n_mel_valid; ++f) {
        start_scores[f] = static_cast<double>(log_sigmoid_value(wbh_logits[2 * static_cast<size_t>(f)]));
        end_scores[f]   = static_cast<double>(log_sigmoid_value(wbh_logits[2 * static_cast<size_t>(f) + 1]));
    }
    start_scores[n_mel_valid] = start_scores[n_mel_valid - 1];
    end_scores[n_mel_valid]   = end_scores[n_mel_valid - 1];

    // 5. boundary placement.
    std::vector<std::pair<int, int>> boundaries;
    if (!detail::place_word_boundaries(start_scores.data(), end_scores.data(), n_positions, out.anchors,
                                       params.window_frames, params.penalty, params.min_duration_frames, boundaries)) {
        out.error = "infeasible word boundary placement";
        return out;
    }
    out.words.reserve(timed.size());
    for (size_t w = 0; w < timed.size(); ++w) {
        AlignedWord aw;
        aw.text        = timed[w]->text;
        aw.start_frame = boundaries[w].first;
        aw.end_frame   = boundaries[w].second;
        out.words.push_back(std::move(aw));
    }
    return out;
}

}  // namespace transcribe::cohere_v2
