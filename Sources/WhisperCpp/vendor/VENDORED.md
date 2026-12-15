whisper.cpp, a subset of the release, unmodified.

Source: https://github.com/ggml-org/whisper.cpp
Tag: v1.9.6
Commit: 96ec4d9823e9d0211944172da35f9f29134af990
License: MIT (see whisper.cpp/LICENSE; ggml is part of the same repository
under the same license).

Vendored, in their upstream layout under whisper.cpp/:
- include/whisper.h, src/whisper.cpp, src/whisper-arch.h, src/whisper-logging.h
- src/aneforge/whisper-aneforge.h (header only, see below)
- ggml/include: the public headers of ggml core and the CPU, BLAS and Metal backends
- ggml/src: ggml core (ggml-base), the backend registry, ggml-cpu with the
  arm64 kernels (arch/arm) plus the amx and tiled sources its build lists,
  ggml-blas, and ggml-metal with its kernel sources

Left out: every other backend (CUDA, Vulkan, SYCL, OpenCL, ...), the other
CPU architectures, KleidiAI, llamafile, Core ML, OpenVINO, Vitis AI, Parakeet,
the examples, bindings, models and tests.

Vorssaint's own files beside vendor/:
- WhisperCppBridge.cpp and include/WhisperCppBridge.h: the C API Swift imports.
- WhisperCppAneForgeStub.cpp replaces src/aneforge/whisper-aneforge.cpp, which
  dlopen()s a library named by an environment variable. The stub is never
  available, so no code is loaded from outside the app.
- The bridge unsets, when the app is loaded and before any ggml call, the
  environment variables through which the unmodified sources would run or
  load outside code: GGML_BACKTRACE_LLDB (ggml.c runs gdb or lldb on an
  abort), GGML_BACKEND_PATH (ggml-backend-reg.cpp loads a backend library)
  and ANEFORGE_ENCODER (whisper.cpp loads an encoder). Check new releases
  for other such variables.
- config/ggml-version.h stands in for the header ggml's CMake generates.
- Tools/build-whisper-cpp.sh compiles all of it (CPU + Accelerate + BLAS +
  Metal with the kernel sources embedded, as GGML_METAL_EMBED_LIBRARY does)
  into a static library; build.sh links it.

To update: shallow-clone the new tag outside the repository, copy the same
files over these, add any new source the upstream CMake lists for the same
backends to Tools/build-whisper-cpp.sh (and any new Metal kernel to its
METAL_KERNELS list), bump the tag, commit and WHISPER_VERSION here, in
config/ggml-version.h, in the build script and in Package.swift, then run
`./build.sh --test-suite=dictation` (with the
VORSSAINT_WHISPER_TEST_* variables described in Tests/WhisperEngineTests.swift
for a real transcription).
