// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

// vorssaint-llm: runs the local language model that corrects Dictation's
// transcripts. It is a process of its own so its copy of ggml never shares an
// address space with the speech engine's, and the app can free the model's
// memory by ending it.
//
// Protocol: one JSON object per line on stdin, one per line on stdout.
// On start it writes {"ready":true,"llama":"<version>"}. Requests carry an
// integer "id" that the reply repeats, with "ok" and either the result or
// "error":
//   {"op":"load","id":1,"model":"/path.gguf","context":4096,"gpu_layers":-1}
//       -> {"id":1,"ok":true,"thinks":false,"template":"model"|"chatml"}
//   {"op":"warm","id":2,"system":"..."}   evaluates the prompt up to the
//       user's text, so the next generate with that system message only
//       processes the transcript -> {"id":2,"ok":true,"tokens":N}
//   {"op":"generate","id":3,"system":"...","user":"...","max_tokens":512,
//    "stop":["</transcript>"],"no_think":true}
//       -> {"id":3,"ok":true,"text":"...","finish":"end"|"stop"|"length",
//           "prompt_tokens":N,"reused_tokens":N,"generated_tokens":N,
//           "prompt_ms":N,"generate_ms":N}
//   {"op":"cancel","id":3}   stops generate 3 early; it replies
//       {"id":3,"ok":false,"error":"cancelled"}. Read while a request runs.
//   {"op":"ping","id":4} -> {"id":4,"ok":true}
//   {"op":"quit"} or end of input: frees the model and exits.
// Sampling is greedy. Logs go to stderr; stdout carries only the protocol.

#include "llama.h"
#include "llama-version.h"
#include "nlohmann/json.hpp"

#include <algorithm>
#include <atomic>
#include <chrono>
#include <clocale>
#include <condition_variable>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <deque>
#include <iostream>
#include <mutex>
#include <string>
#include <utility>
#include <thread>
#include <unistd.h>
#include <vector>

using json = nlohmann::json;

namespace {

constexpr size_t kMaxRequestBytes = 1 << 20;
constexpr int kChunkTokens = 512;
constexpr const char *kSentinel = "\x01VORSSAINT_USER\x01";

FILE *g_protocol = nullptr;
std::mutex g_protocolMutex;
std::atomic<bool> g_inputClosed{false};
std::atomic<long long> g_cancelledID{-1};

void send(const json &message) {
    const std::string line = message.dump(-1, ' ', false, json::error_handler_t::replace);
    std::lock_guard<std::mutex> lock(g_protocolMutex);
    std::fwrite(line.data(), 1, line.size(), g_protocol);
    std::fputc('\n', g_protocol);
    std::fflush(g_protocol);
}

void fail(long long id, const std::string &error) { send({{"id", id}, {"ok", false}, {"error", error}}); }

class Inbox {
public:
    void push(json request) {
        { std::lock_guard<std::mutex> lock(mutex_); requests_.push_back(std::move(request)); }
        ready_.notify_one();
    }
    void close() {
        { std::lock_guard<std::mutex> lock(mutex_); closed_ = true; }
        ready_.notify_all();
    }
    bool pop(json &request) {
        std::unique_lock<std::mutex> lock(mutex_);
        ready_.wait(lock, [this] { return closed_ || !requests_.empty(); });
        if (requests_.empty()) return false;
        request = std::move(requests_.front());
        requests_.pop_front();
        return true;
    }
private:
    std::mutex mutex_;
    std::condition_variable ready_;
    std::deque<json> requests_;
    bool closed_ = false;
};

Inbox g_inbox;

/// Reads requests on its own thread, so a cancel arrives while a generation runs.
void readRequests() {
    std::string line;
    while (std::getline(std::cin, line)) {
        if (line.empty()) continue;
        if (line.size() > kMaxRequestBytes) { fail(-1, "request too large"); continue; }
        json request = json::parse(line, nullptr, false);
        if (request.is_discarded() || !request.is_object()) { fail(-1, "bad request"); continue; }
        if (request.value("op", "") == "cancel") { g_cancelledID = request.value("id", -1LL); continue; }
        g_inbox.push(std::move(request));
    }
    g_inputClosed = true;
    g_inbox.close();
}

void logErrors(ggml_log_level level, const char *text, void *) {
    if (level >= GGML_LOG_LEVEL_ERROR) std::fputs(text, stderr);
}

long long elapsedMs(std::chrono::steady_clock::time_point since) {
    return std::chrono::duration_cast<std::chrono::milliseconds>(std::chrono::steady_clock::now() - since).count();
}

/// Removes every <think>…</think> block and Gemma 4's <|channel>…<channel|>
/// thought block (an unclosed one at the end, or a closing tag whose opening
/// tag was part of the chat template prompt), and keeps only gpt-oss's final
/// channel when it wrote another one first.
std::string strippingThoughts(std::string text) {
    static const std::string finalChannel = "<|channel|>final<|message|>";
    const size_t answer = text.rfind(finalChannel);
    if (answer != std::string::npos) text.erase(0, answer + finalChannel.size());
    const std::pair<std::string, std::string> blocks[] = {{"<think>", "</think>"}, {"<|channel>", "<channel|>"}};
    for (const auto &[openTag, closeTag] : blocks) {
        for (size_t open; (open = text.find(openTag)) != std::string::npos;) {
            const size_t close = text.find(closeTag, open);
            text.erase(open, close == std::string::npos ? std::string::npos : close + closeTag.size() - open);
        }
        const size_t strayClose = text.rfind(closeTag);
        if (strayClose != std::string::npos) text.erase(0, strayClose + closeTag.size());
    }
    return text;
}

/// Chat formats this llama.cpp's built-in templates don't cover as the model expects.
enum class Dialect {
    standard,
    /// Gemma 4's <|turn>role … <turn|> turns, which llama_chat_apply_template doesn't know.
    gemma4,
    /// gpt-oss's harmony format: reasoning in an analysis channel before the final one.
    harmony,
};

struct Engine {
    llama_model *model = nullptr;
    llama_context *context = nullptr;
    llama_sampler *sampler = nullptr;
    llama_batch_ext *batch = nullptr;
    const llama_vocab *vocab = nullptr;
    std::string path, chatTemplate;
    Dialect dialect = Dialect::standard;
    bool usesFallbackTemplate = false, thinks = false, emptyThoughtChannel = false;
    std::vector<llama_token> evaluated;   // the tokens in the KV cache, in order
    long long running = -1;               // the request being served

    ~Engine() { unload(); }

    void unload() {
        if (batch) llama_batch_ext_free(batch);
        if (sampler) llama_sampler_free(sampler);
        if (context) llama_free(context);
        if (model) llama_model_free(model);
        batch = nullptr; sampler = nullptr; context = nullptr; model = nullptr; vocab = nullptr;
        path.clear(); chatTemplate.clear(); evaluated.clear();
    }

    bool cancelled() const { return g_inputClosed || (running >= 0 && g_cancelledID == running); }

    static bool abortRequested(void *data) { return static_cast<Engine *>(data)->cancelled(); }

    std::string load(const std::string &file, int contextTokens, int gpuLayers) {
        if (model && file == path) return "";
        unload();
        llama_model_params modelParams = llama_model_default_params();
        modelParams.n_gpu_layers = gpuLayers;
        modelParams.progress_callback = [](float, void *) { return true; };   // no progress dots on stderr
        model = llama_model_load_from_file(file.c_str(), modelParams);
        if (!model) return "the model could not be loaded";
        llama_context_params contextParams = llama_context_default_params();
        contextParams.n_ctx = static_cast<uint32_t>(contextTokens);
        contextParams.n_batch = static_cast<uint32_t>(kChunkTokens);
        contextParams.n_ubatch = static_cast<uint32_t>(kChunkTokens);
        contextParams.n_seq_max = 1;
        const int cores = static_cast<int>(std::max(1u, std::thread::hardware_concurrency()));
        contextParams.n_threads = std::min(cores, 4);
        contextParams.n_threads_batch = std::min(cores, 8);
        contextParams.abort_callback = abortRequested;
        contextParams.abort_callback_data = this;
        contextParams.no_perf = true;
        context = llama_init_from_model(model, contextParams);
        if (!context) { unload(); return "the model's context could not be created"; }
        sampler = llama_sampler_chain_init(llama_sampler_chain_default_params());
        llama_sampler_chain_add(sampler, llama_sampler_init_greedy());
        batch = llama_batch_ext_init(context);
        vocab = llama_model_get_vocab(model);
        if (!batch || !vocab) { unload(); return "the model could not be prepared"; }

        const char *embedded = llama_model_chat_template(model, nullptr);
        chatTemplate = embedded ? embedded : "";
        auto mentions = [&](const char *text) { return chatTemplate.find(text) != std::string::npos; };
        dialect = mentions("<|turn>") && mentions("<turn|>") ? Dialect::gemma4
            : mentions("<|start|>") && mentions("<|channel|>") ? Dialect::harmony
            : Dialect::standard;
        // The larger Gemma 4 models are prompted with an empty thought when thinking is off.
        emptyThoughtChannel = dialect == Dialect::gemma4 && mentions("<|channel>thought\\n<channel|>");
        llama_chat_message probe{"user", "x"};
        usesFallbackTemplate = dialect != Dialect::gemma4 && (chatTemplate.empty()
            || llama_chat_apply_template(chatTemplate.c_str(), &probe, 1, true, nullptr, 0) < 0);
        thinks = dialect == Dialect::standard && (mentions("<think>") || mentions("enable_thinking"));
        if (usesFallbackTemplate) chatTemplate = "chatml";
        path = file;
        return "";
    }

    bool format(const std::string &system, const std::string &user, bool noThink, std::string &out) const {
        if (dialect == Dialect::gemma4) {
            // What Gemma 4's own template writes; the tokenizer adds <bos>.
            out.clear();
            if (!system.empty()) out += "<|turn>system\n" + system + "<turn|>\n";
            out += "<|turn>user\n" + user + "<turn|>\n<|turn>model\n";
            if (noThink && emptyThoughtChannel) out += "<|channel>thought\n<channel|>";
            return true;
        }
        llama_chat_message messages[2];
        size_t count = 0;
        if (!system.empty()) messages[count++] = {"system", system.c_str()};
        messages[count++] = {"user", user.c_str()};
        std::vector<char> buffer(2 * (system.size() + user.size()) + 512);
        int length = llama_chat_apply_template(chatTemplate.c_str(), messages, count, true,
                                               buffer.data(), static_cast<int32_t>(buffer.size()));
        if (length > static_cast<int>(buffer.size())) {
            buffer.resize(static_cast<size_t>(length));
            length = llama_chat_apply_template(chatTemplate.c_str(), messages, count, true,
                                               buffer.data(), static_cast<int32_t>(buffer.size()));
        }
        if (length < 0) return false;
        out.assign(buffer.data(), static_cast<size_t>(length));
        // gpt-oss always reasons first: an empty analysis message moves it straight to its answer.
        if (noThink && dialect == Dialect::harmony) {
            out += "<|channel|>analysis<|message|><|end|><|start|>assistant<|channel|>final<|message|>";
            return true;
        }
        // What the model's own template writes when enable_thinking is false.
        if (noThink && thinks) {
            auto endsWith = [&](const char *suffix) {
                const size_t n = std::strlen(suffix);
                return out.size() >= n && out.compare(out.size() - n, n, suffix) == 0;
            };
            if (endsWith("<think>\n")) out += "\n</think>\n\n";
            else if (endsWith("<think>")) out += "\n\n</think>\n\n";
            else out += "<think>\n\n</think>\n\n";
        }
        return true;
    }

    bool tokenize(const std::string &text, std::vector<llama_token> &tokens) const {
        int count = -llama_tokenize(vocab, text.c_str(), static_cast<int32_t>(text.size()), nullptr, 0, true, true);
        if (count <= 0) return false;
        tokens.resize(static_cast<size_t>(count));
        return llama_tokenize(vocab, text.c_str(), static_cast<int32_t>(text.size()), tokens.data(), count, true, true) == count;
    }

    /// Feeds tokens at the end of the cache, `kChunkTokens` at a time; logits only for the last.
    int decode(const llama_token *tokens, size_t count) {
        for (size_t start = 0; start < count; start += kChunkTokens) {
            if (cancelled()) return 2;
            const size_t end = std::min(count, start + kChunkTokens);
            llama_batch_ext_clear(batch);
            for (size_t i = start; i < end; ++i) {
                const int32_t index = llama_batch_ext_add_token(batch, 0, tokens[i]);
                if (index < 0) return -1;
                const llama_pos position = static_cast<llama_pos>(evaluated.size() + (i - start));
                llama_batch_ext_set_pos(batch, index, &position);
            }
            llama_batch_ext_set_output_logits(batch, static_cast<int32_t>(end - start - 1), end == count);
            const int status = llama_process(context, LLAMA_PROCESS_TYPE_DECODE, batch);
            if (status != 0) return status;
            evaluated.insert(evaluated.end(), tokens + start, tokens + end);
        }
        return 0;
    }

    /// Keeps the cached tokens `prompt` starts with and evaluates the rest. Returns how many were reused.
    int prefill(const std::vector<llama_token> &prompt, bool needsLogits, size_t &reused) {
        size_t common = 0;
        while (common < evaluated.size() && common < prompt.size() && evaluated[common] == prompt[common]) ++common;
        if (needsLogits && common == prompt.size() && common > 0) --common;   // the last token gives the logits
        if (common < evaluated.size()) {
            llama_memory_t memory = llama_get_memory(context);
            // Recurrent and hybrid models can't drop part of their state; start over.
            if (!llama_memory_seq_rm(memory, 0, static_cast<llama_pos>(common), -1)) {
                llama_memory_clear(memory, true);
                common = 0;
            }
            evaluated.resize(common);
        }
        reused = common;
        if (common == prompt.size()) return 0;
        return decode(prompt.data() + common, prompt.size() - common);
    }

    void warm(long long id, const json &request) {
        if (!model) return fail(id, "no model loaded");
        std::string formatted;
        if (!format(request.value("system", ""), kSentinel, false, formatted)) return fail(id, "the chat template failed");
        const size_t cut = formatted.find(kSentinel);
        if (cut == std::string::npos) return fail(id, "the chat template failed");
        std::vector<llama_token> prefix;
        if (!tokenize(formatted.substr(0, cut), prefix)) return fail(id, "tokenizing failed");
        size_t reused = 0;
        running = id;
        const int status = prefill(prefix, false, reused);
        running = -1;
        if (status == 2) return fail(id, "cancelled");
        if (status != 0) { evaluated.clear(); llama_memory_clear(llama_get_memory(context), true); return fail(id, "evaluating failed"); }
        send({{"id", id}, {"ok", true}, {"tokens", prefix.size()}, {"reused_tokens", reused}});
    }

    void generate(long long id, const json &request) {
        if (!model) return fail(id, "no model loaded");
        const auto started = std::chrono::steady_clock::now();
        std::string formatted;
        if (!format(request.value("system", ""), request.value("user", ""), request.value("no_think", true), formatted)) {
            return fail(id, "the chat template failed");
        }
        std::vector<llama_token> prompt;
        if (!tokenize(formatted, prompt)) return fail(id, "tokenizing failed");
        const size_t limit = llama_n_ctx(context);
        if (prompt.size() + 16 > limit) return fail(id, "the text is too long for the model");
        const int maxTokens = static_cast<int>(std::min<size_t>(std::max(1, request.value("max_tokens", 512)), limit - prompt.size()));
        std::vector<std::string> stops;
        if (request.contains("stop") && request["stop"].is_array()) {
            for (const auto &stop : request["stop"]) if (stop.is_string() && !stop.get<std::string>().empty()) stops.push_back(stop.get<std::string>());
        }

        running = id;
        size_t reused = 0;
        int status = prefill(prompt, true, reused);
        if (status == 0) llama_synchronize(context);   // the GPU finishes the prompt before the clock stops
        const long long promptMs = elapsedMs(started);
        const auto generating = std::chrono::steady_clock::now();
        std::string text, finish = "length";
        int generated = 0;
        llama_sampler_reset(sampler);
        while (status == 0 && generated < maxTokens) {
            if (cancelled()) { status = 2; break; }
            const llama_token token = llama_sampler_sample(sampler, context, -1);
            if (llama_vocab_is_eog(vocab, token)) { finish = "end"; break; }
            char piece[256];
            // Special pieces too, so a <think> block shows and can be removed.
            const int length = llama_token_to_piece(vocab, token, piece, sizeof piece, 0, true);
            if (length < 0) { status = -1; break; }
            const size_t before = text.size();
            text.append(piece, static_cast<size_t>(length));
            ++generated;
            bool stopped = false;
            for (const auto &stop : stops) {
                const size_t at = text.find(stop, before >= stop.size() ? before - stop.size() + 1 : 0);
                if (at != std::string::npos) { text.erase(at); stopped = true; break; }
            }
            if (stopped) { finish = "stop"; break; }
            status = decode(&token, 1);
        }
        running = -1;
        if (status == 2) return fail(id, "cancelled");
        if (status != 0) {
            evaluated.clear();
            llama_memory_clear(llama_get_memory(context), true);
            return fail(id, "generating failed");
        }
        send({{"id", id}, {"ok", true}, {"text", strippingThoughts(text)}, {"finish", finish},
              {"prompt_tokens", prompt.size()}, {"reused_tokens", reused}, {"generated_tokens", generated},
              {"prompt_ms", promptMs}, {"generate_ms", elapsedMs(generating)}});
    }
};

void handle(Engine &engine, const std::string &op, long long id, const json &request) {
    if (op == "ping") return send({{"id", id}, {"ok", true}});
    if (op == "warm") return engine.warm(id, request);
    if (op == "generate") return engine.generate(id, request);
    if (op != "load") return fail(id, "unknown op");
    const std::string file = request.value("model", "");
    const int contextTokens = std::clamp(request.value("context", 4096), 512, 32768);
    const std::string error = file.empty() ? "no model given" : engine.load(file, contextTokens, request.value("gpu_layers", -1));
    if (!error.empty()) return fail(id, error);
    send({{"id", id}, {"ok", true}, {"thinks", engine.thinks}, {"template", engine.usesFallbackTemplate ? "chatml" : "model"}});
}

}  // namespace

int main() {
    std::setlocale(LC_NUMERIC, "C");
    // ggml reads these to run a debugger on an abort or load a backend library
    // from elsewhere; the app starts this helper with an empty environment, and
    // this keeps a direct launch just as closed.
    unsetenv("GGML_BACKTRACE_LLDB");
    unsetenv("GGML_BACKEND_PATH");
    // Only protocol lines may reach stdout: keep a private handle to it and send
    // anything else that writes to file descriptor 1 to stderr.
    const int protocolDescriptor = dup(STDOUT_FILENO);
    if (protocolDescriptor < 0 || dup2(STDERR_FILENO, STDOUT_FILENO) < 0) return 1;
    g_protocol = fdopen(protocolDescriptor, "w");
    if (!g_protocol) return 1;

    llama_log_set(logErrors, nullptr);
    llama_backend_init();
    std::thread reader(readRequests);
    reader.detach();
    send({{"ready", true}, {"llama", LLAMA_VERSION}});

    {
        Engine engine;
        json request;
        while (g_inbox.pop(request)) {
            long long id = -1;
            try {
                id = request.value("id", -1LL);
                const std::string op = request.value("op", "");
                if (op == "quit") break;
                handle(engine, op, id, request);
            } catch (const std::exception &) {
                engine.running = -1;
                fail(id, "bad request");
            }
        }
    }
    llama_backend_free();
    std::fflush(g_protocol);
    std::_Exit(0);
}
