// swift-tools-version:5.9
// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import PackageDescription

let transcribeHeaderPaths = [
    "config", "vendor/transcribe.cpp/include", "vendor/transcribe.cpp/src",
    "vendor/transcribe.cpp/ggml/include", "vendor/transcribe.cpp/ggml/src", "vendor/transcribe.cpp/ggml/src/ggml-cpu",
]
let transcribeDefines: [(String, String?)] = [
    ("NDEBUG", nil), ("_XOPEN_SOURCE", "600"), ("_DARWIN_C_SOURCE", nil), ("GGML_SCHED_MAX_COPIES", "4"),
    ("GGML_USE_CPU", nil), ("GGML_USE_ACCELERATE", nil), ("ACCELERATE_NEW_LAPACK", nil), ("GGML_USE_CPU_REPACK", nil),
    ("GGML_USE_LLAMAFILE", nil), ("TRANSCRIBE_BUILD", nil), ("TRANSCRIBE_STATIC", nil), ("TRANSCRIBE_HAS_BLAS", "1"),
    ("MINIZ_NO_INFLATE_APIS", nil), ("MINIZ_NO_STDIO", nil), ("MINIZ_NO_TIME", nil), ("MINIZ_NO_ZLIB_COMPATIBLE_NAMES", nil),
]
let ggml = "vendor/transcribe.cpp/ggml/src"

let transcribeSources: [String] = [
    "TranscribeCppBridge.cpp", "vendor/transcribe.cpp/src",
    "\(ggml)/ggml.c", "\(ggml)/ggml.cpp", "\(ggml)/ggml-alloc.c", "\(ggml)/ggml-backend.cpp",
    "\(ggml)/ggml-backend-meta.cpp", "\(ggml)/ggml-opt.cpp", "\(ggml)/ggml-threading.cpp",
    "\(ggml)/ggml-quants.c", "\(ggml)/gguf.cpp", "\(ggml)/ggml-backend-dl.cpp", "\(ggml)/ggml-backend-reg.cpp",
    "\(ggml)/ggml-cpu/ggml-cpu.c", "\(ggml)/ggml-cpu/ggml-cpu.cpp", "\(ggml)/ggml-cpu/repack.cpp",
    "\(ggml)/ggml-cpu/hbm.cpp", "\(ggml)/ggml-cpu/quants.c", "\(ggml)/ggml-cpu/traits.cpp",
    "\(ggml)/ggml-cpu/amx/amx.cpp", "\(ggml)/ggml-cpu/amx/mmq.cpp", "\(ggml)/ggml-cpu/tiled/tiled.cpp",
    "\(ggml)/ggml-cpu/tiled/tiled-kernel.cpp", "\(ggml)/ggml-cpu/binary-ops.cpp", "\(ggml)/ggml-cpu/unary-ops.cpp",
    "\(ggml)/ggml-cpu/vec.cpp", "\(ggml)/ggml-cpu/ops.cpp", "\(ggml)/ggml-cpu/arch/arm/quants.c",
    "\(ggml)/ggml-cpu/arch/arm/repack.cpp", "\(ggml)/ggml-cpu/llamafile/sgemm.cpp",
]

let transcribeCSettings: [CSetting] = transcribeHeaderPaths.map { .headerSearchPath($0) }
    + transcribeDefines.map { .define($0.0, to: $0.1) }
let transcribeCXXSettings: [CXXSetting] = transcribeHeaderPaths.map { .headerSearchPath($0) }
    + transcribeDefines.map { .define($0.0, to: $0.1) }

let package = Package(
    name: "Vorssaint",
    platforms: [.macOS(.v14)],
    targets: [
        .systemLibrary(
            name: "CoreAudioTapCompat",
            path: "Sources/CoreAudioTapCompat"
        ),
        .systemLibrary(
            name: "HIDEventSystem",
            path: "Sources/HIDEventSystem"
        ),
        .systemLibrary(
            name: "VMStatisticsCompat",
            path: "Sources/VMStatisticsCompat"
        ),
        .target(
            name: "RecorderGIFCodec",
            path: "Sources/RecorderGIFCodec",
            sources: ["RecorderGIFCodec.c", "vendor/cgif/cgif_raw.c"]
        ),
        // For editors and indexing: CPU and Accelerate only (build.sh also embeds Metal kernels).
        .target(
            name: "TranscribeCpp",
            path: "Sources/TranscribeCpp",
            exclude: [
                "module.modulemap", "vendor/VENDORED.md", "vendor/transcribe.cpp/LICENSE",
                "vendor/transcribe.cpp/THIRD-PARTY-LICENSES.md", "vendor/transcribe.cpp/ggml/LICENSE",
                "vendor/transcribe.cpp/ggml/UPSTREAM", "vendor/transcribe.cpp/src/third_party/miniz/LICENSE",
                "vendor/transcribe.cpp/src/third_party/miniz/UPSTREAM", "vendor/transcribe.cpp/src/third_party/silero_vad",
                "vendor/transcribe.cpp/src/arch/cohere_v2/unicode_data.inc", "\(ggml)/ggml-metal",
            ],
            sources: transcribeSources,
            publicHeadersPath: "include",
            cSettings: transcribeCSettings,
            cxxSettings: transcribeCXXSettings,
            linkerSettings: [.linkedFramework("Accelerate"), .linkedLibrary("c++")]
        ),
        .executableTarget(
            name: "Vorssaint",
            dependencies: ["VMStatisticsCompat", "HIDEventSystem", "CoreAudioTapCompat", "RecorderGIFCodec",
                           "TranscribeCpp"],
            path: "Sources/Vorssaint"
        )
    ],
    cxxLanguageStandard: .cxx17
)
