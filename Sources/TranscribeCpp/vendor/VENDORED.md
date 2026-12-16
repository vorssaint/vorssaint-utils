transcribe.cpp, a subset of the release, unmodified.

Source: https://github.com/handy-computer/transcribe.cpp
Version: 0.6.0
Commit: fcdf11c
License: MIT (see transcribe.cpp/LICENSE and transcribe.cpp/THIRD-PARTY-LICENSES.md;
ggml is bundled under MIT in transcribe.cpp/ggml/LICENSE, commit 2ca32666e16586ff4e8008b8c92f2e534b8e4f51).

Vendored, in their upstream layout under transcribe.cpp/:
- include/transcribe.h and include/transcribe/*.h
- src/: core dispatcher, ASR/diarization/langid/VAD/turn modules, conformer/sanm/causal_lm/granite_conformer
  helpers, all registered model architectures under src/arch/, and src/third_party/miniz
- ggml/include: public headers of ggml core and the CPU and Metal backends
- ggml/src: ggml core (ggml-base), the backend registry, ggml-cpu with arm64 kernels
  (arch/arm) plus amx, tiled and llamafile sgemm, and ggml-metal with its kernel sources

Left out: every other GPU backend (CUDA, Vulkan, SYCL, OpenCL, ROCm, ...), non-arm64 CPU
architectures, bindings, examples, CLI tools, models and tests.

Vorssaint's own files beside vendor/:
- TranscribeCppBridge.cpp and include/TranscribeCppBridge.h: the C API Swift imports.
- module.modulemap: exports the C bridge and links libc++, Accelerate, Foundation and Metal.
- The bridge unsets, at library load and before any ggml/transcribe call, the environment
  variables through which the unmodified sources would run or load outside code or read/write
  unselected files: GGML_BACKTRACE_LLDB, GGML_BACKEND_PATH, TRANSCRIBE_DUMP_DIR,
  TRANSCRIBE_MEL_FROM_REF, TRANSCRIBE_NEMOTRON3_DIAR_COMPRESS_FROM_REF,
  TRANSCRIBE_TEST_DEV_INIT_THROW, TRANSCRIBE_TEST_TEARDOWN_THROW, and
  TRANSCRIBE_TEST_METAL_NO_SIMDGROUP_MM. Check new releases for other such variables.
- config/ggml-version.h stands in for the header ggml's CMake generates.
- Tools/build-transcribe-cpp.sh compiles all of it (CPU + Accelerate + llamafile + Metal with
  the kernel sources embedded, as GGML_METAL_EMBED_LIBRARY does) into a static library;
  build.sh links it.

To update: shallow-clone the new tag/commit outside the repository, copy the same files over
these, sync TRANSCRIBE_SOURCES and METAL_KERNELS in Tools/build-transcribe-cpp.sh (and sources
in Package.swift), bump the version/commit here, in config/ggml-version.h, in
Tools/build-transcribe-cpp.sh and in WhisperModelCatalog.engineVersion, run
`Tools/update-speech-catalog.py`, then run `./build.sh --test-suite=dictation`.
