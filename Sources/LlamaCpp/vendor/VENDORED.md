llama.cpp, a subset of the release, unmodified.

Source: https://github.com/ggml-org/llama.cpp
Tag: v1.1.1
Commit: 1579b02545274244eb159d204218d8dfab37baf0
License: MIT (see llama.cpp/LICENSE; ggml is part of the same repository
under the same license, and vendor/nlohmann/json.hpp is MIT).

Vendored, in their upstream layout under llama.cpp/:
- include/: the public llama.h C API headers
- src/: llama.cpp core and src/models/ model architectures
- ggml/include: the public headers of ggml core and the CPU, BLAS and Metal backends
- ggml/src: ggml core (ggml-base), the backend registry, ggml-cpu with the
  arm64 kernels (arch/arm) plus the amx and tiled sources its build lists,
  ggml-blas, and ggml-metal with its kernel sources
- vendor/nlohmann: json.hpp and json_fwd.hpp, used by vorssaint-llm.cpp for
  the line-delimited JSON protocol

Left out: every other backend (CUDA, Vulkan, SYCL, OpenCL, ...), the other
CPU architectures, KleidiAI, llamafile, common/, tools/, examples/, server/,
models/ and tests/.

Vorssaint's own files beside vendor/:
- vorssaint-llm.cpp: standalone helper executable that speaks line-delimited
  JSON on stdin/stdout. It runs in its own process so its copy of ggml never
  collides with the speech engine's copy in the main app, and so the app can
  reclaim all model memory by ending the process.
- vorssaint-llm.cpp unsets GGML_BACKTRACE_LLDB and GGML_BACKEND_PATH on start,
  and LocalLanguageModelRunner launches it with an empty environment so ggml
  never loads external backends or launches a debugger. Check new releases
  for other such variables.
- config/llama-version.h and config/ggml-version.h stand in for the headers
  CMake generates.
- Tools/build-llama-cpp.sh compiles all of it (CPU + Accelerate + BLAS +
  Metal with the kernel sources embedded via GGML_METAL_EMBED_LIBRARY) into
  build/objects/llama-cpp/vorssaint-llm; build.sh copies it into
  Contents/Helpers/vorssaint-llm and signs it.

To update: shallow-clone the new tag outside the repository, copy the same
files over these, add any new source the upstream CMake lists for the same
backends to Tools/build-llama-cpp.sh (and any new Metal kernel to its
METAL_KERNELS list), bump the tag, commit and version defines here and in
config/llama-version.h and config/ggml-version.h, then run
`./build.sh --test-suite=dictation` (with VORSSAINT_LLM_TEST_MODEL for a
real local-model correction check).
