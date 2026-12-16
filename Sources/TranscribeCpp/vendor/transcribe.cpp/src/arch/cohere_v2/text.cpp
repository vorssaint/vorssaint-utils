// arch/cohere_v2/text.cpp - tokenizer and text normalization of Cohere
// Transcribe 2 (see text.h for the contract).
//
// Every rule here reproduces a reference component exactly; the component is
// named at each place:
//
//   - HF tokenizers 0.23.3 (the reference env's wheel): AddedVocabulary split
//     (daachorse, LeftmostLongest), normalizers Precompiled (spm_precompiled
//     0.1.4 + the per-grapheme rule of tokenizers/src/normalizers/
//     precompiled.rs), Prepend, Replace; BPE (models/bpe/model.rs merge_word,
//     word.rs merge_all); decoders Replace, ByteFallback, Fuse, Strip;
//     Tokenizer::decode (skip_special_tokens).
//   - unicode-segmentation 1.13.3 (linked by tokenizers): extended grapheme
//     clusters, Unicode 17.0.0, its rule order (grapheme.rs check_pair).
//   - CPython 3.13 / unicodedata 15.1.0: NFKC, str.casefold, str.isspace,
//     str.isdigit, str.strip, unicodedata.category.
//   - the processor (processing_cohere_asr_v2.py): _normalize_ctc_text,
//     _group_word_pieces, _map_to_ctc_labels, _is_chinese_or_japanese_*.
//
// Text is UTF-8. Invalid UTF-8 (which a Python str cannot hold) is read as
// U+FFFD per offending byte.

#include "text.h"

#include "gguf.h"
#include "transcribe-log.h"

#include <algorithm>
#include <cstdio>
#include <cstring>
#include <queue>

namespace transcribe::cohere_v2 {

namespace {

#include "unicode_data.inc"

constexpr uint32_t kReplacementChar = 0xFFFD;
constexpr char     kWordStartUtf8[] = "\xE2\x96\x81";  // U+2581 ▁

constexpr int32_t kTokenTypeUnknown = 2;
constexpr int32_t kTokenTypeControl = 3;
// stt.cohere_v2.ctc.token_to_label: >= 0 label, -1 the piece normalizes to ""
// (skipped), -2 the piece is outside the CTC vocabulary.
constexpr int32_t kLabelMissing     = -2;

// ---------------------------------------------------------------------------
// UTF-8
// ---------------------------------------------------------------------------

// Decodes the code point at s[i] (strict: no overlongs, surrogates or values
// above U+10FFFF, as Rust's str / Python's codec) and advances i. An invalid
// sequence gives U+FFFD and advances one byte.
uint32_t utf8_next(const char * s, size_t n, size_t & i) {
    const auto b0 = static_cast<uint8_t>(s[i]);
    if (b0 < 0x80) {
        i += 1;
        return b0;
    }
    size_t   len = 0;
    uint32_t cp  = 0;
    uint32_t min = 0;
    if ((b0 & 0xE0) == 0xC0) {
        len = 2;
        cp  = b0 & 0x1F;
        min = 0x80;
    } else if ((b0 & 0xF0) == 0xE0) {
        len = 3;
        cp  = b0 & 0x0F;
        min = 0x800;
    } else if ((b0 & 0xF8) == 0xF0) {
        len = 4;
        cp  = b0 & 0x07;
        min = 0x10000;
    } else {
        i += 1;
        return kReplacementChar;
    }
    if (i + len > n) {
        i += 1;
        return kReplacementChar;
    }
    for (size_t k = 1; k < len; ++k) {
        const auto b = static_cast<uint8_t>(s[i + k]);
        if ((b & 0xC0) != 0x80) {
            i += 1;
            return kReplacementChar;
        }
        cp = (cp << 6) | (b & 0x3F);
    }
    if (cp < min || cp > 0x10FFFF || (cp >= 0xD800 && cp <= 0xDFFF)) {
        i += 1;
        return kReplacementChar;
    }
    i += len;
    return cp;
}

bool utf8_valid(const uint8_t * s, size_t n) {
    size_t i = 0;
    while (i < n) {
        const size_t   start = i;
        const uint32_t cp    = utf8_next(reinterpret_cast<const char *>(s), n, i);
        if (cp == kReplacementChar &&
            !(i - start == 3 && s[start] == 0xEF && s[start + 1] == 0xBF && s[start + 2] == 0xBD)) {
            return false;
        }
    }
    return true;
}

void utf8_append(std::string & out, uint32_t cp) {
    if (cp < 0x80) {
        out.push_back(static_cast<char>(cp));
    } else if (cp < 0x800) {
        out.push_back(static_cast<char>(0xC0 | (cp >> 6)));
        out.push_back(static_cast<char>(0x80 | (cp & 0x3F)));
    } else if (cp < 0x10000) {
        out.push_back(static_cast<char>(0xE0 | (cp >> 12)));
        out.push_back(static_cast<char>(0x80 | ((cp >> 6) & 0x3F)));
        out.push_back(static_cast<char>(0x80 | (cp & 0x3F)));
    } else {
        out.push_back(static_cast<char>(0xF0 | (cp >> 18)));
        out.push_back(static_cast<char>(0x80 | ((cp >> 12) & 0x3F)));
        out.push_back(static_cast<char>(0x80 | ((cp >> 6) & 0x3F)));
        out.push_back(static_cast<char>(0x80 | (cp & 0x3F)));
    }
}

std::vector<uint32_t> to_cps(const std::string & s) {
    std::vector<uint32_t> out;
    out.reserve(s.size());
    size_t i = 0;
    while (i < s.size()) {
        out.push_back(utf8_next(s.data(), s.size(), i));
    }
    return out;
}

std::string from_cps(const std::vector<uint32_t> & cps) {
    std::string out;
    out.reserve(cps.size());
    for (uint32_t cp : cps) {
        utf8_append(out, cp);
    }
    return out;
}

// ---------------------------------------------------------------------------
// Unicode properties (generated tables)
// ---------------------------------------------------------------------------

template <size_t N> bool in_ranges(const uint32_t (&table)[N][2], uint32_t cp) {
    const auto * it =
        std::upper_bound(table, table + N, cp, [](uint32_t c, const uint32_t (&r)[2]) { return c < r[0]; });
    return it != table && cp <= (*(it - 1))[1];
}

// unicodedata.category(chr(cp))[0]
char major_class(uint32_t cp) {
    if (cp < 0x80) {  // the table's first runs, inline
        if ((cp | 0x20) >= 'a' && (cp | 0x20) <= 'z') {
            return 'L';
        }
        if (cp >= '0' && cp <= '9') {
            return 'N';
        }
        if (cp < 0x20 || cp == 0x7F) {
            return 'C';
        }
        if (cp == ' ') {
            return 'Z';
        }
    }
    const uint32_t * it = std::upper_bound(kMajorStart, kMajorStart + kMajorCount, cp);
    return kMajorClass[(it - kMajorStart) - 1];
}

// str.isspace
bool py_isspace(uint32_t cp) {
    if (cp < 0x80) {
        return cp == ' ' || (cp >= 0x09 && cp <= 0x0D) || (cp >= 0x1C && cp <= 0x1F);
    }
    return std::binary_search(std::begin(kPySpace), std::end(kPySpace), cp);
}

// str.isdigit
bool py_isdigit(uint32_t cp) {
    if (cp < 0x80) {
        return cp >= '0' && cp <= '9';
    }
    return in_ranges(kPyDigit, cp);
}

int ccc(uint32_t cp) {
    if (cp < 0x300) {
        return 0;
    }
    const auto * it = std::upper_bound(std::begin(kCcc), std::end(kCcc), cp,
                                       [](uint32_t c, const uint32_t (&r)[3]) { return c < r[0]; });
    if (it != std::begin(kCcc) && cp <= (*(it - 1))[1]) {
        return static_cast<int>((*(it - 1))[2]);
    }
    return 0;
}

// Sequence of `cp` in an {cp, off << 8 | len} index, or nullptr.
template <size_t N>
const uint32_t * lookup_seq(const uint32_t (&index)[N][2], const uint32_t * data, uint32_t cp, uint32_t & len) {
    const auto * it =
        std::lower_bound(index, index + N, cp, [](const uint32_t (&r)[2], uint32_t c) { return r[0] < c; });
    if (it == index + N || (*it)[0] != cp) {
        return nullptr;
    }
    len = (*it)[1] & 0xFF;
    return data + ((*it)[1] >> 8);
}

// Hangul (Unicode ch. 3.12, as CPython's unicodedata).
constexpr uint32_t kSBase = 0xAC00, kLBase = 0x1100, kVBase = 0x1161, kTBase = 0x11A7;
constexpr uint32_t kLCount = 19, kVCount = 21, kTCount = 28, kNCount = kVCount * kTCount, kSCount = kLCount * kNCount;

uint32_t compose_second_min() {
    uint32_t m = 0xFFFFFFFF;
    for (const auto & r : kCompose) {
        m = std::min(m, r[1]);
    }
    return std::min(m, kVBase);
}

uint32_t compose_pair(uint32_t a, uint32_t b) {
    static const uint32_t second_min = compose_second_min();
    if (b < second_min) {
        return 0;
    }
    if (a >= kLBase && a < kLBase + kLCount && b >= kVBase && b < kVBase + kVCount) {
        return kSBase + ((a - kLBase) * kVCount + (b - kVBase)) * kTCount;
    }
    if (a >= kSBase && a < kSBase + kSCount && (a - kSBase) % kTCount == 0 && b > kTBase && b < kTBase + kTCount) {
        return a + (b - kTBase);
    }
    const auto * it = std::lower_bound(std::begin(kCompose), std::end(kCompose), std::make_pair(a, b),
                                       [](const uint32_t (&r)[3], const std::pair<uint32_t, uint32_t> & k) {
                                           return r[0] != k.first ? r[0] < k.first : r[1] < k.second;
                                       });
    if (it != std::end(kCompose) && (*it)[0] == a && (*it)[1] == b) {
        return (*it)[2];
    }
    return 0;
}

// unicodedata.normalize("NFKC", s): full compatibility decomposition,
// canonical ordering, canonical composition (UAX #15).
std::vector<uint32_t> nfkc_cps(const std::vector<uint32_t> & in) {
    std::vector<uint32_t> d;
    d.reserve(in.size() + 8);
    for (uint32_t cp : in) {
        if (cp >= kSBase && cp < kSBase + kSCount) {
            const uint32_t s = cp - kSBase;
            d.push_back(kLBase + s / kNCount);
            d.push_back(kVBase + (s % kNCount) / kTCount);
            if (s % kTCount != 0) {
                d.push_back(kTBase + s % kTCount);
            }
            continue;
        }
        uint32_t         len = 0;
        const uint32_t * seq = cp < 0xA0 ? nullptr : lookup_seq(kNfkdIndex, kNfkdData, cp, len);
        if (seq) {
            d.insert(d.end(), seq, seq + len);
        } else {
            d.push_back(cp);
        }
    }
    // Canonical ordering: stable sort of each run of non-starters by ccc.
    std::vector<int> cls(d.size());
    for (size_t i = 0; i < d.size(); ++i) {
        cls[i] = ccc(d[i]);
    }
    for (size_t i = 0; i < d.size();) {
        if (cls[i] == 0) {
            ++i;
            continue;
        }
        size_t j = i;
        while (j < d.size() && cls[j] != 0) {
            ++j;
        }
        if (j - i > 1) {
            std::vector<std::pair<int, uint32_t>> run;
            run.reserve(j - i);
            for (size_t k = i; k < j; ++k) {
                run.emplace_back(cls[k], d[k]);
            }
            std::stable_sort(run.begin(), run.end(), [](const auto & x, const auto & y) { return x.first < y.first; });
            for (size_t k = i; k < j; ++k) {
                cls[k] = run[k - i].first;
                d[k]   = run[k - i].second;
            }
        }
        i = j;
    }
    // Canonical composition.
    if (d.empty()) {
        return d;
    }
    size_t   starter_pos = 0;
    uint32_t starter     = d[0];
    int      last_class  = cls[0] == 0 ? 0 : 256;  // a leading non-starter blocks
    size_t   out         = 1;
    for (size_t i = 1; i < d.size(); ++i) {
        const uint32_t ch       = d[i];
        const int      ch_class = cls[i];
        const uint32_t comp     = compose_pair(starter, ch);
        if (comp != 0 && (last_class < ch_class || last_class == 0)) {
            d[starter_pos] = comp;
            starter        = comp;
            continue;
        }
        if (ch_class == 0) {
            starter_pos = out;
            starter     = ch;
        }
        last_class = ch_class;
        d[out++]   = ch;
    }
    d.resize(out);
    return d;
}

// str.casefold of one code point, appended.
void casefold_append(std::vector<uint32_t> & out, uint32_t cp) {
    if (cp < 0x80) {
        out.push_back(cp >= 'A' && cp <= 'Z' ? cp + 0x20 : cp);
        return;
    }
    uint32_t         len = 0;
    const uint32_t * seq = lookup_seq(kFoldIndex, kFoldData, cp, len);
    if (seq) {
        out.insert(out.end(), seq, seq + len);
    } else {
        out.push_back(cp);
    }
}

bool is_cjk_or_kana(uint32_t cp) {
    return (0x4E00 <= cp && cp <= 0x9FFF) || (0x3400 <= cp && cp <= 0x4DBF) || (0x20000 <= cp && cp <= 0x2A6DF) ||
           (0x2A700 <= cp && cp <= 0x2B73F) || (0x2B740 <= cp && cp <= 0x2B81F) || (0x2B820 <= cp && cp <= 0x2CEAF) ||
           (0xF900 <= cp && cp <= 0xFAFF) || (0x2F800 <= cp && cp <= 0x2FA1F) || (0x3040 <= cp && cp <= 0x30FF) ||
           (0x31F0 <= cp && cp <= 0x31FF) || (0xFF66 <= cp && cp <= 0xFF9F);
}

// darts-clone unit offset (spm_precompiled DoubleArray).
inline size_t unit_offset(uint32_t unit) {
    return static_cast<size_t>((unit >> 10) << ((unit & (1u << 9)) >> 6));
}

bool is_no_space_language(const std::string & language) {
    return language == "ja" || language == "zh";
}

// ---------------------------------------------------------------------------
// Extended grapheme clusters (unicode-segmentation 1.13.3, Unicode 17.0.0)
// ---------------------------------------------------------------------------

GraphemeCat grapheme_cat(uint32_t cp) {
    if (cp <= 0x7E) {  // the crate's ASCII fast path (same values as the table)
        return cp >= 0x20 ? GC_Any : cp == 0x0A ? GC_LF : cp == 0x0D ? GC_CR : GC_Control;
    }
    const auto * it = std::upper_bound(std::begin(kGraphemeCat), std::end(kGraphemeCat), cp,
                                       [](uint32_t c, const uint32_t (&r)[3]) { return c < r[0]; });
    if (it != std::begin(kGraphemeCat) && cp <= (*(it - 1))[1]) {
        return static_cast<GraphemeCat>((*(it - 1))[2]);
    }
    return GC_Any;
}

bool incb_extend(uint32_t cp) {
    return cp >= 0x300 && in_ranges(kInCBExtend, cp);
}

bool incb_linker(uint32_t cp) {
    return std::binary_search(std::begin(kInCBLinker), std::end(kInCBLinker), cp);
}

// Byte offsets of the extended grapheme cluster boundaries of s, 0 and
// s.size() included (`s.graphemes(true)`). The crate's GraphemeCursor decides
// each boundary with check_pair (GB3 GB4 GB5 GB6 GB7 GB8 GB9 GB9a GB9b GB9c
// GB11 GB12/13 GB999, in that order) and scans back over the text for GB9c,
// GB11 and GB12/13; the same scans are tracked forward here (O(n)).
std::vector<size_t> grapheme_bounds(const char * s, size_t n) {
    std::vector<size_t> out;
    out.push_back(0);
    if (n == 0) {
        return out;
    }
    size_t      i              = 0;
    uint32_t    cp             = utf8_next(s, n, i);
    GraphemeCat before         = grapheme_cat(cp);
    // State of the text up to and including the char before the candidate
    // boundary.
    bool        incb_consonant = false;  // last char neither InCB linker nor Extend is InCB_Consonant
    bool        incb_linked    = false;  // a linker follows it
    bool        ep_extend      = false;  // the text ends with ExtPict Extend*
    bool        ep_zwj         = false;  // the text ends with ExtPict Extend* ZWJ
    int         ri_run         = 0;      // regional indicators at the end of the text

    auto advance_state = [&](uint32_t c, GraphemeCat cat) {
        if (c < 0x80) {  // ASCII: no InCB value, no Extend / ExtPict / ZWJ / RI
            incb_consonant = false;
            incb_linked    = false;
            ep_zwj         = false;
            ep_extend      = false;
            ri_run         = 0;
            return;
        }
        if (incb_linker(c)) {
            incb_linked = true;
        } else if (!incb_extend(c)) {
            incb_consonant = cat == GC_InCB_Consonant;
            incb_linked    = false;
        }
        ep_zwj = cat == GC_ZWJ && ep_extend;
        if (cat == GC_Extended_Pictographic) {
            ep_extend = true;
        } else if (cat != GC_Extend) {
            ep_extend = false;
        }
        ri_run = cat == GC_Regional_Indicator ? ri_run + 1 : 0;
    };
    advance_state(cp, before);

    while (i < n) {
        const size_t      pos   = i;
        const uint32_t    c     = utf8_next(s, n, i);
        const GraphemeCat after = grapheme_cat(c);
        bool              brk;
        if (before == GC_CR && after == GC_LF) {
            brk = false;                             // GB3
        } else if (before == GC_Control || before == GC_CR || before == GC_LF) {
            brk = true;                              // GB4
        } else if (after == GC_Control || after == GC_CR || after == GC_LF) {
            brk = true;                              // GB5
        } else if (before == GC_L && (after == GC_L || after == GC_V || after == GC_LV || after == GC_LVT)) {
            brk = false;                             // GB6
        } else if ((before == GC_LV || before == GC_V) && (after == GC_V || after == GC_T)) {
            brk = false;                             // GB7
        } else if ((before == GC_LVT || before == GC_T) && after == GC_T) {
            brk = false;                             // GB8
        } else if (after == GC_Extend || after == GC_ZWJ) {
            brk = false;                             // GB9
        } else if (after == GC_SpacingMark) {
            brk = false;                             // GB9a
        } else if (before == GC_Prepend) {
            brk = false;                             // GB9b
        } else if (after == GC_InCB_Consonant) {
            brk = !(incb_consonant && incb_linked);  // GB9c
        } else if (before == GC_ZWJ && after == GC_Extended_Pictographic) {
            brk = !ep_zwj;                           // GB11
        } else if (before == GC_Regional_Indicator && after == GC_Regional_Indicator) {
            brk = ri_run % 2 == 0;                   // GB12, GB13
        } else {
            brk = true;                              // GB999
        }
        if (brk) {
            out.push_back(pos);
        }
        advance_state(c, after);
        before = after;
    }
    out.push_back(n);
    return out;
}

// ---------------------------------------------------------------------------
// Decoder pipeline (HF tokenizers decoders)
// ---------------------------------------------------------------------------

// ByteFallback's test: a 6-byte token "<0x" XX ">" whose XX parses with
// Rust's u8::from_str_radix(_, 16) (which also takes a leading '+').
bool byte_token_value(const std::string & t, uint8_t & value) {
    if (t.size() != 6 || t.compare(0, 3, "<0x") != 0 || t[5] != '>') {
        return false;
    }
    auto hex = [](char c, int & v) {
        if (c >= '0' && c <= '9') {
            v = c - '0';
        } else if (c >= 'a' && c <= 'f') {
            v = c - 'a' + 10;
        } else if (c >= 'A' && c <= 'F') {
            v = c - 'A' + 10;
        } else {
            return false;
        }
        return true;
    };
    int hi = 0, lo = 0;
    if (t[3] == '+') {
        if (!hex(t[4], lo)) {
            return false;
        }
        value = static_cast<uint8_t>(lo);
        return true;
    }
    if (!hex(t[3], hi) || !hex(t[4], lo)) {
        return false;
    }
    value = static_cast<uint8_t>(hi * 16 + lo);
    return true;
}

// decoders.Sequence[Replace("▁", " "), ByteFallback, Fuse, Strip(" ", 1, 0)]
std::string run_decoder(const std::vector<const std::string *> & tokens) {
    std::string          fused;
    std::vector<uint8_t> bytes;
    auto                 flush = [&]() {
        if (bytes.empty()) {
            return;
        }
        if (utf8_valid(bytes.data(), bytes.size())) {
            fused.append(reinterpret_cast<const char *>(bytes.data()), bytes.size());
        } else {
            for (size_t k = 0; k < bytes.size(); ++k) {
                fused += "\xEF\xBF\xBD";  // one U+FFFD per byte of the run
            }
        }
        bytes.clear();
    };
    std::string replaced;
    for (const std::string * t : tokens) {
        replaced.clear();
        for (size_t k = 0; k < t->size();) {
            if (t->compare(k, 3, kWordStartUtf8) == 0) {
                replaced.push_back(' ');
                k += 3;
            } else {
                replaced.push_back((*t)[k++]);
            }
        }
        uint8_t b = 0;
        if (byte_token_value(replaced, b)) {
            bytes.push_back(b);
            continue;
        }
        flush();
        fused += replaced;
    }
    flush();
    if (!fused.empty() && fused[0] == ' ') {
        fused.erase(0, 1);
    }
    return fused;
}

}  // namespace

// ---------------------------------------------------------------------------
// Loading
// ---------------------------------------------------------------------------

namespace {

bool read_str_array(const gguf_context * g, const char * key, std::vector<std::string> & out) {
    const int64_t id = gguf_find_key(g, key);
    if (id < 0 || gguf_get_kv_type(g, id) != GGUF_TYPE_ARRAY || gguf_get_arr_type(g, id) != GGUF_TYPE_STRING) {
        return false;
    }
    const size_t n = gguf_get_arr_n(g, id);
    out.resize(n);
    for (size_t i = 0; i < n; ++i) {
        out[i] = gguf_get_arr_str(g, id, i);
    }
    return true;
}

bool read_i32_array(const gguf_context * g, const char * key, std::vector<int32_t> & out) {
    const int64_t id = gguf_find_key(g, key);
    if (id < 0 || gguf_get_kv_type(g, id) != GGUF_TYPE_ARRAY || gguf_get_arr_type(g, id) != GGUF_TYPE_INT32) {
        return false;
    }
    const size_t n = gguf_get_arr_n(g, id);
    out.resize(n);
    if (n > 0) {
        std::memcpy(out.data(), gguf_get_arr_data(g, id), n * sizeof(int32_t));
    }
    return true;
}

bool read_u8_array(const gguf_context * g, const char * key, std::vector<uint8_t> & out) {
    const int64_t id = gguf_find_key(g, key);
    if (id < 0 || gguf_get_kv_type(g, id) != GGUF_TYPE_ARRAY ||
        (gguf_get_arr_type(g, id) != GGUF_TYPE_UINT8 && gguf_get_arr_type(g, id) != GGUF_TYPE_INT8)) {
        return false;
    }
    const size_t n = gguf_get_arr_n(g, id);
    out.resize(n);
    if (n > 0) {
        std::memcpy(out.data(), gguf_get_arr_data(g, id), n);
    }
    return true;
}

bool read_id(const gguf_context * g, const char * key, int32_t & out) {
    const int64_t id = gguf_find_key(g, key);
    if (id < 0) {
        return false;
    }
    if (gguf_get_kv_type(g, id) == GGUF_TYPE_UINT32) {
        out = static_cast<int32_t>(gguf_get_val_u32(g, id));
        return true;
    }
    if (gguf_get_kv_type(g, id) == GGUF_TYPE_INT32) {
        out = gguf_get_val_i32(g, id);
        return true;
    }
    return false;
}

transcribe_status gguf_error(const char * what) {
    log_msg(TRANSCRIBE_LOG_LEVEL_ERROR, "cohere_v2: tokenizer: %s", what);
    return TRANSCRIBE_ERR_GGUF;
}

}  // namespace

transcribe_status TextProcessor::load(const gguf_context * gguf) {
    if (!read_str_array(gguf, "tokenizer.ggml.tokens", tokens_) || tokens_.empty()) {
        return gguf_error("tokenizer.ggml.tokens missing or not a string array");
    }
    const size_t n = tokens_.size();
    if (!read_i32_array(gguf, "tokenizer.ggml.token_type", token_type_) || token_type_.size() != n) {
        return gguf_error("tokenizer.ggml.token_type missing or not int32[n_tokens]");
    }
    if (!read_i32_array(gguf, "stt.cohere_v2.ctc.token_to_label", token_to_label_) || token_to_label_.size() != n) {
        return gguf_error("stt.cohere_v2.ctc.token_to_label missing or not int32[n_tokens]");
    }
    for (int32_t v : token_to_label_) {
        if (v < kLabelMissing) {
            return gguf_error("stt.cohere_v2.ctc.token_to_label holds an unknown sentinel");
        }
    }
    if (!read_id(gguf, "tokenizer.ggml.unknown_token_id", unk_id_) || unk_id_ < 0 ||
        static_cast<size_t>(unk_id_) >= n) {
        return gguf_error("tokenizer.ggml.unknown_token_id missing or out of range");
    }
    if (!read_u8_array(gguf, "tokenizer.ggml.precompiled_charsmap", charsmap_)) {
        return gguf_error("tokenizer.ggml.precompiled_charsmap missing or not a byte array");
    }
    std::vector<std::string> merges;
    if (!read_str_array(gguf, "tokenizer.ggml.merges", merges)) {
        return gguf_error("tokenizer.ggml.merges missing or not a string array");
    }

    // Vocabulary.
    piece_to_id_.clear();
    piece_to_id_.reserve(n);
    char_to_id_.clear();
    added_nodes_.assign(1, AddedNode{});
    for (size_t i = 0; i < n; ++i) {
        const std::string & t = tokens_[i];
        if (!piece_to_id_.emplace(t, static_cast<int32_t>(i)).second) {
            return gguf_error("duplicate token in tokenizer.ggml.tokens");
        }
        size_t k = 0;
        if (!t.empty()) {
            const uint32_t cp = utf8_next(t.data(), t.size(), k);
            if (k == t.size()) {
                char_to_id_.emplace(cp, static_cast<int32_t>(i));
            }
        }
        // The added vocabulary (all special, not normalized): <unk> and the
        // CONTROL tokens.
        if (token_type_[i] == kTokenTypeControl || token_type_[i] == kTokenTypeUnknown) {
            if (t.empty()) {
                return gguf_error("empty special token");
            }
            int32_t node = 0;
            for (unsigned char c : t) {
                int32_t next = -1;
                for (const auto & e : added_nodes_[node].next) {
                    if (e.first == c) {
                        next = e.second;
                        break;
                    }
                }
                if (next < 0) {
                    next = static_cast<int32_t>(added_nodes_.size());
                    added_nodes_[node].next.emplace_back(c, next);
                    added_nodes_.push_back(AddedNode{});
                }
                node = next;
            }
            added_nodes_[node].id = static_cast<int32_t>(i);
        }
    }
    for (int b = 0; b < 256; ++b) {
        char name[8];
        std::snprintf(name, sizeof(name), "<0x%02X>", b);
        const auto it = piece_to_id_.find(name);
        byte_id_[b]   = it == piece_to_id_.end() ? -1 : it->second;
    }

    for (uint32_t c = 0; c < 128; ++c) {
        const auto it = char_to_id_.find(c);
        ascii_id_[c]  = it == char_to_id_.end() ? -1 : it->second;
    }

    // Merges: rank = line index; a later duplicate pair overrides an earlier
    // one (HF collects the merge list into a map).
    size_t table_size = 16;
    merge_shift_      = 60;
    while (table_size < merges.size() * 2) {
        table_size *= 2;
        merge_shift_ -= 1;
    }
    merge_table_.assign(table_size, MergeRule{});
    for (size_t r = 0; r < merges.size(); ++r) {
        const std::string & m  = merges[r];
        const size_t        sp = m.find(' ');
        if (sp == std::string::npos) {
            return gguf_error("tokenizer.ggml.merges entry without a space");
        }
        const auto a = piece_to_id_.find(m.substr(0, sp));
        const auto b = piece_to_id_.find(m.substr(sp + 1));
        const auto c = piece_to_id_.find(m.substr(0, sp) + m.substr(sp + 1));
        if (a == piece_to_id_.end() || b == piece_to_id_.end() || c == piece_to_id_.end()) {
            return gguf_error("tokenizer.ggml.merges entry outside the vocabulary");
        }
        const uint64_t key  = (static_cast<uint64_t>(a->second) << 32) | static_cast<uint32_t>(b->second);
        size_t         slot = static_cast<size_t>((key * 0x9E3779B97F4A7C15ull) >> merge_shift_);
        while (merge_table_[slot].key != ~0ull && merge_table_[slot].key != key) {
            slot = (slot + 1) & (table_size - 1);
        }
        merge_table_[slot] = MergeRule{ key, static_cast<int32_t>(r), c->second };
    }

    // Precompiled charsmap: u32 LE trie byte size, darts-clone units, then
    // the NUL-separated normalized strings.
    if (charsmap_.size() < 4) {
        return gguf_error("precompiled charsmap too short");
    }
    const uint32_t trie_bytes = static_cast<uint32_t>(charsmap_[0]) | (static_cast<uint32_t>(charsmap_[1]) << 8) |
                                (static_cast<uint32_t>(charsmap_[2]) << 16) |
                                (static_cast<uint32_t>(charsmap_[3]) << 24);
    const size_t   n_units    = trie_bytes / 4;
    if (4 + n_units * 4 > charsmap_.size() || n_units == 0) {
        return gguf_error("precompiled charsmap: trie size out of range");
    }
    trie_units_.resize(n_units);
    for (size_t u = 0; u < n_units; ++u) {
        const uint8_t * p = charsmap_.data() + 4 + 4 * u;
        trie_units_[u]    = static_cast<uint32_t>(p[0]) | (static_cast<uint32_t>(p[1]) << 8) |
                            (static_cast<uint32_t>(p[2]) << 16) | (static_cast<uint32_t>(p[3]) << 24);
    }
    pool_offset_ = 4 + n_units * 4;
    if (!utf8_valid(charsmap_.data() + pool_offset_, charsmap_.size() - pool_offset_)) {
        return gguf_error("precompiled charsmap: normalized strings are not UTF-8");
    }
    // Bytes the trie has a key starting with (a first step that fails means
    // no match): lets the normalizer skip the walk for most ASCII.
    for (int c = 0; c < 256; ++c) {
        const size_t node = unit_offset(trie_units_[0]) ^ static_cast<size_t>(c);
        trie_root_[c] =
            c != 0 && node < n_units && (trie_units_[node] & ((1u << 31) | 0xFFu)) == static_cast<uint32_t>(c);
    }
    return TRANSCRIBE_OK;
}

const TextProcessor::MergeRule * TextProcessor::find_merge(int32_t left, int32_t right) const {
    const uint64_t key  = (static_cast<uint64_t>(left) << 32) | static_cast<uint32_t>(right);
    const size_t   mask = merge_table_.size() - 1;
    size_t         slot = static_cast<size_t>((key * 0x9E3779B97F4A7C15ull) >> merge_shift_);
    while (true) {
        const MergeRule & r = merge_table_[slot];
        if (r.key == key) {
            return &r;
        }
        if (r.key == ~0ull) {
            return nullptr;
        }
        slot = (slot + 1) & mask;
    }
}

bool TextProcessor::is_special(int32_t id) const {
    return id >= 0 && static_cast<size_t>(id) < token_type_.size() &&
           (token_type_[id] == kTokenTypeControl || token_type_[id] == kTokenTypeUnknown);
}

const std::string & TextProcessor::token(int32_t id) const {
    static const std::string empty;
    return id >= 0 && static_cast<size_t>(id) < tokens_.size() ? tokens_[id] : empty;
}

// ---------------------------------------------------------------------------
// Normalizer
// ---------------------------------------------------------------------------

// spm_precompiled Precompiled::transform: the FIRST (shortest) result of the
// darts-clone common_prefix_search over the bytes (stopping at a NUL byte),
// as the normalized string it points to.
bool TextProcessor::charsmap_transform(const char * s, size_t n, const char *& out, size_t & out_len) const {
    const size_t n_units = trie_units_.size();
    size_t       node    = 0;
    uint32_t     unit    = trie_units_[0];
    node ^= unit_offset(unit);
    for (size_t k = 0; k < n; ++k) {
        const auto c = static_cast<uint8_t>(s[k]);
        if (c == 0) {
            break;
        }
        node ^= c;
        if (node >= n_units) {
            return false;
        }
        unit = trie_units_[node];
        if ((unit & ((1u << 31) | 0xFFu)) != c) {
            return false;
        }
        node ^= unit_offset(unit);
        if ((unit >> 8) & 1u) {
            if (node >= n_units) {
                return false;
            }
            const size_t value  = trie_units_[node] & ((1u << 31) - 1);
            const char * pool   = reinterpret_cast<const char *>(charsmap_.data()) + pool_offset_;
            const size_t pool_n = charsmap_.size() - pool_offset_;
            if (value > pool_n) {
                return false;
            }
            size_t end = value;
            while (end < pool_n && pool[end] != 0) {
                ++end;
            }
            out     = pool + value;
            out_len = end - value;
            return true;
        }
    }
    return false;
}

std::string TextProcessor::normalize(const std::string & segment) const {
    // Precompiled (tokenizers normalizers/precompiled.rs): per extended
    // grapheme cluster, a cluster shorter than 6 bytes with a charsmap match
    // is replaced WHOLE by the match's normalization; otherwise each char is
    // transformed on its own (kept when it has no match).
    std::string               out;
    const std::vector<size_t> bounds = grapheme_bounds(segment.data(), segment.size());
    out.reserve(segment.size() + 8);
    for (size_t g = 0; g + 1 < bounds.size(); ++g) {
        const char * gs = segment.data() + bounds[g];
        const size_t gn = bounds[g + 1] - bounds[g];
        const char * norm;
        size_t       norm_len;
        if (gn == 1 && !trie_root_[static_cast<uint8_t>(gs[0])]) {
            out.push_back(gs[0]);
            continue;
        }
        if (gn < 6 && charsmap_transform(gs, gn, norm, norm_len)) {
            out.append(norm, norm_len);
            continue;
        }
        for (size_t k = 0; k < gn;) {
            const size_t start = k;
            utf8_next(gs, gn, k);
            if (charsmap_transform(gs + start, k - start, norm, norm_len)) {
                out.append(norm, norm_len);
            } else {
                out.append(gs + start, k - start);
            }
        }
    }
    if (out.empty()) {
        return out;  // Prepend only touches a non-empty string
    }
    // Prepend("▁"), Replace(" ", "▁")
    std::string res = kWordStartUtf8;
    res.reserve(out.size() * 2 + 3);
    for (char c : out) {
        if (c == ' ') {
            res += kWordStartUtf8;
        } else {
            res.push_back(c);
        }
    }
    return res;
}

// ---------------------------------------------------------------------------
// BPE (tokenizers models/bpe: merge_word + Word::merge_all)
// ---------------------------------------------------------------------------

void TextProcessor::bpe(const std::string & w, std::vector<int32_t> & ids) const {
    struct Symbol {
        int32_t c;
        int32_t prev;
        int32_t next;
        int32_t len;
    };

    std::vector<Symbol> sym;
    sym.reserve(w.size());
    auto add = [&](int32_t c, int32_t byte_len) {
        const auto n = static_cast<int32_t>(sym.size());
        if (!sym.empty()) {
            sym.back().next = n;
        }
        sym.push_back(Symbol{ c, n - 1, -1, byte_len });
    };
    // merge_word: one symbol per char; a char outside the vocabulary becomes
    // its <0xNN> byte tokens, else <unk> (fused across consecutive chars).
    int32_t unk_len = -1;  // pending <unk>, -1 = none
    for (size_t i = 0; i < w.size();) {
        const size_t   start = i;
        const uint32_t cp    = utf8_next(w.data(), w.size(), i);
        const auto     len   = static_cast<int32_t>(i - start);
        int32_t        id    = -1;
        if (cp < 128) {
            id = ascii_id_[cp];
        } else {
            const auto it = char_to_id_.find(cp);
            id            = it == char_to_id_.end() ? -1 : it->second;
        }
        if (id >= 0) {
            if (unk_len >= 0) {
                add(unk_id_, unk_len);
                unk_len = -1;
            }
            add(id, len);
            continue;
        }
        bool have_bytes = true;
        for (size_t k = start; k < i; ++k) {
            have_bytes = have_bytes && byte_id_[static_cast<uint8_t>(w[k])] >= 0;
        }
        if (have_bytes) {
            // as HF: a pending <unk> is not flushed before byte tokens
            for (size_t k = start; k < i; ++k) {
                add(byte_id_[static_cast<uint8_t>(w[k])], 1);
            }
            continue;
        }
        unk_len = unk_len >= 0 ? unk_len + len : len;  // fuse_unk
    }
    if (unk_len >= 0) {
        add(unk_id_, unk_len);
    }

    // merge_all: min-heap on (rank, position); stale entries are skipped when
    // the pair at the position no longer merges into the entry's new id.
    // Entries with equal (rank, pos) are identical (a rank names one pair).
    struct Merge {
        uint64_t order;  // rank << 32 | pos
        int32_t  new_id;

        int32_t pos() const { return static_cast<int32_t>(order & 0xFFFFFFFFu); }
    };

    auto worse = [](const Merge & a, const Merge & b) {
        return a.order > b.order;
    };
    auto make = [](int32_t pos, const MergeRule * m) {
        return Merge{ (static_cast<uint64_t>(m->rank) << 32) | static_cast<uint32_t>(pos), m->new_id };
    };
    std::vector<Merge> heap_storage;
    heap_storage.reserve(sym.size() * 2);
    std::priority_queue<Merge, std::vector<Merge>, decltype(worse)> queue(worse, std::move(heap_storage));
    for (size_t i = 0; i + 1 < sym.size(); ++i) {
        if (const MergeRule * m = find_merge(sym[i].c, sym[i + 1].c)) {
            queue.push(make(static_cast<int32_t>(i), m));
        }
    }
    while (!queue.empty()) {
        const Merge top = queue.top();
        queue.pop();
        const int32_t top_pos = top.pos();
        Symbol &      cur     = sym[top_pos];
        if (cur.len == 0 || cur.next == -1) {
            continue;
        }
        const int32_t     next_pos = cur.next;
        const Symbol      right    = sym[next_pos];
        const MergeRule * m        = find_merge(cur.c, right.c);
        if (m == nullptr || m->new_id != top.new_id) {
            continue;
        }
        cur.c = top.new_id;
        cur.len += right.len;
        cur.next          = right.next;
        sym[next_pos].len = 0;
        if (right.next > -1 && static_cast<size_t>(right.next) < sym.size()) {
            sym[right.next].prev = top_pos;
        }
        if (cur.prev >= 0) {
            if (const MergeRule * pm = find_merge(sym[cur.prev].c, cur.c)) {
                queue.push(make(cur.prev, pm));
            }
        }
        if (cur.next >= 0 && static_cast<size_t>(cur.next) < sym.size()) {
            if (const MergeRule * nm = find_merge(cur.c, sym[cur.next].c)) {
                queue.push(make(top_pos, nm));
            }
        }
    }
    for (const Symbol & s : sym) {
        if (s.len != 0) {
            ids.push_back(s.c);
        }
    }
}

// ---------------------------------------------------------------------------
// Encode / decode
// ---------------------------------------------------------------------------

std::vector<int32_t> TextProcessor::encode(const std::string & text) const {
    std::vector<int32_t> ids;
    ids.reserve(text.size() / 3 + 4);
    // AddedVocabulary split on the raw text, leftmost-longest; the rest is
    // normalized and BPE-encoded per segment (no pre-tokenizer).
    auto encode_segment = [&](size_t a, size_t b) {
        if (a >= b) {
            return;
        }
        const std::string norm = normalize(text.substr(a, b - a));
        if (!norm.empty()) {
            bpe(norm, ids);
        }
    };
    size_t seg_start = 0;
    for (size_t i = 0; i < text.size();) {
        int32_t node = 0, match_id = -1;
        size_t  match_end = 0;
        for (size_t k = i; k < text.size(); ++k) {
            int32_t next = -1;
            for (const auto & e : added_nodes_[node].next) {
                if (e.first == static_cast<uint8_t>(text[k])) {
                    next = e.second;
                    break;
                }
            }
            if (next < 0) {
                break;
            }
            node = next;
            if (added_nodes_[node].id >= 0) {
                match_id  = added_nodes_[node].id;
                match_end = k + 1;
            }
        }
        if (match_id < 0) {
            ++i;
            continue;
        }
        encode_segment(seg_start, i);
        ids.push_back(match_id);
        i = seg_start = match_end;
    }
    encode_segment(seg_start, text.size());
    return ids;
}

std::string TextProcessor::tokens_to_string(const int32_t * ids, size_t n) const {
    std::vector<const std::string *> toks;
    toks.reserve(n);
    for (size_t i = 0; i < n; ++i) {
        if (ids[i] >= 0 && static_cast<size_t>(ids[i]) < tokens_.size()) {
            toks.push_back(&tokens_[ids[i]]);
        }
    }
    return run_decoder(toks);
}

std::string TextProcessor::decode(const int32_t * ids, size_t n) const {
    // Tokenizer::decode(ids, skip_special_tokens=True): ids outside the
    // vocabulary and special (added) tokens are dropped.
    std::vector<const std::string *> toks;
    toks.reserve(n);
    for (size_t i = 0; i < n; ++i) {
        if (ids[i] >= 0 && static_cast<size_t>(ids[i]) < tokens_.size() && !is_special(ids[i])) {
            toks.push_back(&tokens_[ids[i]]);
        }
    }
    return py_strip(run_decoder(toks));
}

// ---------------------------------------------------------------------------
// CTC labels
// ---------------------------------------------------------------------------

void TextProcessor::map_to_ctc_labels(const std::string &    text,
                                      const std::string &    language,
                                      std::vector<CtcWord> & words,
                                      bool &                 label_error) const {
    words.clear();
    label_error                                = false;
    const std::vector<int32_t>        ids      = encode(text);
    const bool                        no_space = is_no_space_language(language);
    // _group_word_pieces
    std::vector<std::vector<int32_t>> groups;
    for (int32_t id : ids) {
        if (!no_space && !groups.empty() && tokens_[id].compare(0, 3, kWordStartUtf8) != 0) {
            groups.back().push_back(id);
        } else {
            groups.push_back({ id });
        }
    }
    for (const auto & g : groups) {
        CtcWord w;
        w.text                 = tokens_to_string(g.data(), g.size());
        const std::string norm = normalize_ctc_text(w.text, true, language);
        if (!norm.empty()) {
            for (int32_t id : encode(norm)) {
                const int32_t label = token_to_label_[id];
                if (label >= 0) {
                    w.labels.push_back(label);
                } else if (label == kLabelMissing) {
                    label_error = true;
                }
            }
        }
        words.push_back(std::move(w));
    }
}

// ---------------------------------------------------------------------------
// Free functions
// ---------------------------------------------------------------------------

std::string normalize_ctc_text(const std::string & text, bool keep_spaces, const std::string & language) {
    keep_spaces                         = keep_spaces && !is_no_space_language(language);
    const std::vector<uint32_t> nfkc    = nfkc_cps(to_cps(text));
    const size_t                n       = nfkc.size();
    bool                        last_sp = false;
    std::vector<uint32_t>       chars;
    chars.reserve(n);
    for (size_t i = 0; i < n; ++i) {
        const uint32_t c = nfkc[i];
        if (py_isspace(c)) {
            if (keep_spaces && !chars.empty() && !last_sp) {
                chars.push_back(' ');
                last_sp = true;
            }
            continue;
        }
        last_sp       = false;
        const char cl = major_class(c);
        if (cl == 'C') {
            continue;
        }
        if (cl == 'P' || cl == 'S') {
            const bool between_digits = 0 < i && i + 1 < n && py_isdigit(nfkc[i - 1]) && py_isdigit(nfkc[i + 1]);
            if ((c == '.' || c == 0x066B) && (between_digits || !keep_spaces)) {
                chars.push_back('.');
            }
            continue;
        }
        casefold_append(chars, c);
    }
    std::string out = py_strip(from_cps(chars));
    if (!keep_spaces) {
        out.erase(std::remove(out.begin(), out.end(), ' '), out.end());
    }
    return out;
}

bool is_chinese_or_japanese_script(const std::string & text) {
    size_t letters = 0, cjk = 0;
    for (size_t i = 0; i < text.size();) {
        const uint32_t cp = utf8_next(text.data(), text.size(), i);
        if (major_class(cp) == 'L') {
            ++letters;
            cjk += is_cjk_or_kana(cp) ? 1 : 0;
        }
    }
    return 2 * cjk > letters;
}

std::string py_strip(const std::string & s) {
    size_t begin = 0, end = s.size();
    for (size_t i = 0; i < s.size();) {
        const size_t   at = i;
        const uint32_t cp = utf8_next(s.data(), s.size(), i);
        if (!py_isspace(cp)) {
            begin = at;
            break;
        }
        begin = i;
    }
    // trailing: scan forward remembering the end of the last non-space
    size_t last = begin;
    for (size_t i = begin; i < s.size();) {
        const uint32_t cp = utf8_next(s.data(), s.size(), i);
        if (!py_isspace(cp)) {
            last = i;
        }
    }
    end = last;
    return s.substr(begin, end - begin);
}

namespace detail {

std::string nfkc(const std::string & s) {
    return from_cps(nfkc_cps(to_cps(s)));
}

std::string casefold(const std::string & s) {
    std::vector<uint32_t> out;
    for (uint32_t cp : to_cps(s)) {
        casefold_append(out, cp);
    }
    return from_cps(out);
}

std::vector<size_t> grapheme_boundaries(const std::string & s) {
    return grapheme_bounds(s.data(), s.size());
}

}  // namespace detail

}  // namespace transcribe::cohere_v2
