// arch/cohere_v2/text.h - tokenizer and text normalization of Cohere
// Transcribe 2.
//
// INTERNAL to src/arch/cohere_v2/. Ports, from the reference (Transformers
// + its tokenizer.json, run by HF tokenizers):
//
//   - the tokenizer ENCODE path (the word timestamp path re-tokenizes the
//     transcript): added-token split, normalizer Sequence[Precompiled
//     (SentencePiece charsmap, with HF tokenizers' per-grapheme rule),
//     Prepend("▁") (non-empty input only), Replace(" ", "▁")], no
//     pre-tokenizer, BPE with the `tokenizer.ggml.merges` ranks (NOT id
//     order), byte_fallback, fuse_unk;
//   - the DECODE path: decoder Sequence[Replace("▁", " "), ByteFallback,
//     Fuse, Strip(" ", 1, 0)], skip_special_tokens, then the processor's
//     Python str.strip();
//   - `_normalize_ctc_text` (Unicode NFKC, str.casefold, category filter,
//     decimal point between digits, single spaces / none for zh, ja);
//   - `_map_to_ctc_labels` (words grouped by the leading "▁" or one piece
//     per word for zh/ja, each normalized and re-tokenized, pieces mapped
//     through `stt.cohere_v2.ctc.token_to_label`);
//   - `_is_chinese_or_japanese_script` (the language=auto join rule).
//
// Unicode data (unicode_data.inc, scripts/gen_cohere_v2_unicode_data.py):
// NFKC, case folding, general category, Python isspace / isdigit from the
// Python `unicodedata` (15.1.0) of the reference environment; grapheme
// cluster breaks from Unicode 17.0.0, the version of unicode-segmentation
// 1.13.3, which the reference's HF tokenizers 0.23.3 links.

#pragma once

#include "align.h"
#include "transcribe.h"

#include <cstdint>
#include <string>
#include <unordered_map>
#include <utility>
#include <vector>

struct gguf_context;

namespace transcribe::cohere_v2 {

class TextProcessor {
  public:
    // Reads tokenizer.ggml.tokens, tokenizer.ggml.token_type,
    // tokenizer.ggml.merges, tokenizer.ggml.precompiled_charsmap,
    // tokenizer.ggml.unknown_token_id and stt.cohere_v2.ctc.token_to_label.
    // Returns TRANSCRIBE_ERR_GGUF when a key is missing or malformed.
    transcribe_status load(const gguf_context * gguf);

    // HF `tokenizer.encode(text, add_special_tokens=False).ids` (equivalently
    // the ids of `tokenizer.tokenize(text)`).
    std::vector<int32_t> encode(const std::string & text) const;

    // `processor.decode(ids, skip_special_tokens=True)` of one sequence: the
    // tokenizer decode without special tokens, then Python str.strip().
    std::string decode(const int32_t * ids, size_t n) const;

    // `tokenizer.convert_tokens_to_string(pieces)` of the pieces of `ids`
    // (the decoder pipeline; specials are NOT skipped).
    std::string tokens_to_string(const int32_t * ids, size_t n) const;

    // `processor._map_to_ctc_labels(text, language, vocab)`: the words of
    // `text` with their CTC labels. `label_error` = some piece is outside the
    // CTC vocabulary. `language` is a language code or "auto".
    void map_to_ctc_labels(const std::string &    text,
                           const std::string &    language,
                           std::vector<CtcWord> & words,
                           bool &                 label_error) const;

    bool is_special(int32_t id) const;

    int n_tokens() const { return static_cast<int>(tokens_.size()); }

    const std::string & token(int32_t id) const;

    // The normalizer of one segment between added tokens (HF
    // `tokenizer.backend_tokenizer.normalizer.normalize_str(segment)`):
    // Precompiled, then Prepend("▁") when non-empty, Replace(" ", "▁").
    std::string normalize(const std::string & segment) const;

  private:
    // Slot of the merge hash table (open addressing, linear probing).
    struct MergeRule {
        uint64_t key    = ~0ull;  // (left id << 32) | right id; ~0 = empty
        int32_t  rank   = 0;      // line index in tokenizer.ggml.merges
        int32_t  new_id = 0;
    };

    // Node of the byte trie of the added (special) tokens.
    struct AddedNode {
        std::vector<std::pair<uint8_t, int32_t>> next;
        int32_t                                  id = -1;
    };

    // The merge of (left, right), or nullptr.
    const MergeRule * find_merge(int32_t left, int32_t right) const;
    bool              charsmap_transform(const char * s, size_t n, const char *& out, size_t & out_len) const;
    void              bpe(const std::string & normalized, std::vector<int32_t> & ids) const;

    std::vector<std::string>                 tokens_;
    std::vector<int32_t>                     token_type_;
    std::vector<int32_t>                     token_to_label_;
    std::unordered_map<std::string, int32_t> piece_to_id_;
    std::unordered_map<uint32_t, int32_t>    char_to_id_;           // single-code-point pieces
    int32_t                                  ascii_id_[128] = {};   // the same for ASCII, -1 if absent
    std::vector<MergeRule>                   merge_table_;          // power-of-two size
    int                                      merge_shift_  = 64;
    int32_t                                  byte_id_[256] = {};    // <0xNN> pieces, -1 if absent
    std::vector<AddedNode>                   added_nodes_;
    std::vector<uint8_t>                     charsmap_;             // tokenizer.ggml.precompiled_charsmap
    std::vector<uint32_t>                    trie_units_;           // its darts-clone double array
    bool                                     trie_root_[256] = {};  // the trie has a key starting with this byte
    size_t                                   pool_offset_    = 0;   // its normalized strings
    int32_t                                  unk_id_         = 0;
};

// `_normalize_ctc_text(text, keep_spaces, language)`; `language` is a code,
// "auto" or "" (None).
std::string normalize_ctc_text(const std::string & text, bool keep_spaces, const std::string & language);

// `_is_chinese_or_japanese_script(text)`.
bool is_chinese_or_japanese_script(const std::string & text);

// Python `str.strip()` (Unicode whitespace as Python's str.isspace).
std::string py_strip(const std::string & s);

// Internals exposed for tests/cohere_v2_text_check.cpp only.
namespace detail {

// unicodedata.normalize("NFKC", s)
std::string nfkc(const std::string & s);

// str.casefold
std::string casefold(const std::string & s);

// Byte offsets of the extended grapheme cluster boundaries of s (0 and
// s.size() included), as unicode-segmentation 1.13.3 `graphemes(true)`.
std::vector<size_t> grapheme_boundaries(const std::string & s);

}  // namespace detail

}  // namespace transcribe::cohere_v2
