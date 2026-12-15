// swift-tools-version:5.9
// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import PackageDescription

let whisperHeaderPaths = [
    "config", "vendor/whisper.cpp/include", "vendor/whisper.cpp/src",
    "vendor/whisper.cpp/ggml/include", "vendor/whisper.cpp/ggml/src", "vendor/whisper.cpp/ggml/src/ggml-cpu",
]
let whisperDefines: [(String, String?)] = [
    ("NDEBUG", nil), ("_XOPEN_SOURCE", "600"), ("_DARWIN_C_SOURCE", nil), ("GGML_SCHED_MAX_COPIES", "4"),
    ("GGML_USE_CPU", nil), ("GGML_USE_BLAS", nil), ("GGML_USE_ACCELERATE", nil), ("GGML_BLAS_USE_ACCELERATE", nil),
    ("ACCELERATE_NEW_LAPACK", nil), ("ACCELERATE_LAPACK_ILP64", nil), ("GGML_USE_CPU_REPACK", nil),
    ("WHISPER_VERSION", "\"1.9.6\""),
]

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
            name: "WhisperCpp",
            path: "Sources/WhisperCpp",
            exclude: [
                "module.modulemap", "vendor/VENDORED.md",
                "vendor/whisper.cpp/LICENSE", "vendor/whisper.cpp/ggml/src/ggml-metal",
            ],
            sources: [
                "WhisperCppBridge.cpp", "vendor/whisper.cpp/src/whisper.cpp",
                "vendor/whisper.cpp/ggml/src/ggml.c", "vendor/whisper.cpp/ggml/src/ggml.cpp",
                "vendor/whisper.cpp/ggml/src/ggml-alloc.c", "vendor/whisper.cpp/ggml/src/ggml-backend.cpp",
                "vendor/whisper.cpp/ggml/src/ggml-backend-meta.cpp", "vendor/whisper.cpp/ggml/src/ggml-opt.cpp",
                "vendor/whisper.cpp/ggml/src/ggml-threading.cpp", "vendor/whisper.cpp/ggml/src/ggml-quants.c",
                "vendor/whisper.cpp/ggml/src/gguf.cpp", "vendor/whisper.cpp/ggml/src/ggml-backend-dl.cpp",
                "vendor/whisper.cpp/ggml/src/ggml-backend-reg.cpp",
                "vendor/whisper.cpp/ggml/src/ggml-cpu/ggml-cpu.c", "vendor/whisper.cpp/ggml/src/ggml-cpu/ggml-cpu.cpp",
                "vendor/whisper.cpp/ggml/src/ggml-cpu/repack.cpp", "vendor/whisper.cpp/ggml/src/ggml-cpu/hbm.cpp",
                "vendor/whisper.cpp/ggml/src/ggml-cpu/quants.c", "vendor/whisper.cpp/ggml/src/ggml-cpu/traits.cpp",
                "vendor/whisper.cpp/ggml/src/ggml-cpu/amx/amx.cpp", "vendor/whisper.cpp/ggml/src/ggml-cpu/amx/mmq.cpp",
                "vendor/whisper.cpp/ggml/src/ggml-cpu/tiled/tiled.cpp", "vendor/whisper.cpp/ggml/src/ggml-cpu/tiled/tiled-kernel.cpp",
                "vendor/whisper.cpp/ggml/src/ggml-cpu/binary-ops.cpp", "vendor/whisper.cpp/ggml/src/ggml-cpu/unary-ops.cpp",
                "vendor/whisper.cpp/ggml/src/ggml-cpu/vec.cpp", "vendor/whisper.cpp/ggml/src/ggml-cpu/ops.cpp",
                "vendor/whisper.cpp/ggml/src/ggml-cpu/arch/arm/quants.c", "vendor/whisper.cpp/ggml/src/ggml-cpu/arch/arm/repack.cpp",
                "vendor/whisper.cpp/ggml/src/ggml-blas/ggml-blas.cpp",
            ],
            publicHeadersPath: "include",
            cSettings: whisperHeaderPaths.map(CSetting.headerSearchPath) + whisperDefines.map { CSetting.define($0.0, to: $0.1) },
            cxxSettings: whisperHeaderPaths.map(CXXSetting.headerSearchPath) + whisperDefines.map { CXXSetting.define($0.0, to: $0.1) },
            linkerSettings: [.linkedFramework("Accelerate"), .linkedLibrary("c++")]
        ),
        .executableTarget(
            name: "Vorssaint",
            dependencies: ["VMStatisticsCompat", "HIDEventSystem", "CoreAudioTapCompat", "RecorderGIFCodec",
                           "WhisperCpp"],
            path: "Sources/Vorssaint"
        )
    ],
    cxxLanguageStandard: .cxx17
)
