// swift-tools-version:5.9
// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import PackageDescription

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
        // For editors and indexing: the CPU and Accelerate backends only.
        // build.sh (Tools/build-whisper-cpp.sh) also compiles the Metal
        // backend with its kernels embedded, which SwiftPM cannot express.
        .target(
            name: "WhisperCpp",
            path: "Sources/WhisperCpp",
            exclude: [
                "module.modulemap",
                "vendor/VENDORED.md",
                "vendor/whisper.cpp/LICENSE",
                "vendor/whisper.cpp/ggml/src/ggml-metal",
            ],
            sources: [
                "WhisperCppBridge.cpp",
                "WhisperCppAneForgeStub.cpp",
                "vendor/whisper.cpp/src/whisper.cpp",
                "vendor/whisper.cpp/ggml/src/ggml.c",
                "vendor/whisper.cpp/ggml/src/ggml.cpp",
                "vendor/whisper.cpp/ggml/src/ggml-alloc.c",
                "vendor/whisper.cpp/ggml/src/ggml-backend.cpp",
                "vendor/whisper.cpp/ggml/src/ggml-backend-meta.cpp",
                "vendor/whisper.cpp/ggml/src/ggml-opt.cpp",
                "vendor/whisper.cpp/ggml/src/ggml-threading.cpp",
                "vendor/whisper.cpp/ggml/src/ggml-quants.c",
                "vendor/whisper.cpp/ggml/src/gguf.cpp",
                "vendor/whisper.cpp/ggml/src/ggml-backend-dl.cpp",
                "vendor/whisper.cpp/ggml/src/ggml-backend-reg.cpp",
                "vendor/whisper.cpp/ggml/src/ggml-cpu/ggml-cpu.c",
                "vendor/whisper.cpp/ggml/src/ggml-cpu/ggml-cpu.cpp",
                "vendor/whisper.cpp/ggml/src/ggml-cpu/repack.cpp",
                "vendor/whisper.cpp/ggml/src/ggml-cpu/hbm.cpp",
                "vendor/whisper.cpp/ggml/src/ggml-cpu/quants.c",
                "vendor/whisper.cpp/ggml/src/ggml-cpu/traits.cpp",
                "vendor/whisper.cpp/ggml/src/ggml-cpu/amx/amx.cpp",
                "vendor/whisper.cpp/ggml/src/ggml-cpu/amx/mmq.cpp",
                "vendor/whisper.cpp/ggml/src/ggml-cpu/tiled/tiled.cpp",
                "vendor/whisper.cpp/ggml/src/ggml-cpu/tiled/tiled-kernel.cpp",
                "vendor/whisper.cpp/ggml/src/ggml-cpu/binary-ops.cpp",
                "vendor/whisper.cpp/ggml/src/ggml-cpu/unary-ops.cpp",
                "vendor/whisper.cpp/ggml/src/ggml-cpu/vec.cpp",
                "vendor/whisper.cpp/ggml/src/ggml-cpu/ops.cpp",
                "vendor/whisper.cpp/ggml/src/ggml-cpu/arch/arm/quants.c",
                "vendor/whisper.cpp/ggml/src/ggml-cpu/arch/arm/repack.cpp",
                "vendor/whisper.cpp/ggml/src/ggml-blas/ggml-blas.cpp",
            ],
            publicHeadersPath: "include",
            cSettings: [
                .headerSearchPath("config"),
                .headerSearchPath("vendor/whisper.cpp/include"),
                .headerSearchPath("vendor/whisper.cpp/src"),
                .headerSearchPath("vendor/whisper.cpp/ggml/include"),
                .headerSearchPath("vendor/whisper.cpp/ggml/src"),
                .headerSearchPath("vendor/whisper.cpp/ggml/src/ggml-cpu"),
                .define("NDEBUG"),
                .define("_XOPEN_SOURCE", to: "600"),
                .define("_DARWIN_C_SOURCE"),
                .define("GGML_SCHED_MAX_COPIES", to: "4"),
                .define("GGML_USE_CPU"),
                .define("GGML_USE_BLAS"),
                .define("GGML_USE_ACCELERATE"),
                .define("GGML_BLAS_USE_ACCELERATE"),
                .define("ACCELERATE_NEW_LAPACK"),
                .define("ACCELERATE_LAPACK_ILP64"),
                .define("GGML_USE_CPU_REPACK"),
                .define("WHISPER_VERSION", to: "\"1.9.6\""),
            ],
            cxxSettings: [
                .headerSearchPath("config"),
                .headerSearchPath("vendor/whisper.cpp/include"),
                .headerSearchPath("vendor/whisper.cpp/src"),
                .headerSearchPath("vendor/whisper.cpp/ggml/include"),
                .headerSearchPath("vendor/whisper.cpp/ggml/src"),
                .headerSearchPath("vendor/whisper.cpp/ggml/src/ggml-cpu"),
                .define("NDEBUG"),
                .define("_XOPEN_SOURCE", to: "600"),
                .define("_DARWIN_C_SOURCE"),
                .define("GGML_SCHED_MAX_COPIES", to: "4"),
                .define("GGML_USE_CPU"),
                .define("GGML_USE_BLAS"),
                .define("GGML_USE_ACCELERATE"),
                .define("GGML_BLAS_USE_ACCELERATE"),
                .define("ACCELERATE_NEW_LAPACK"),
                .define("ACCELERATE_LAPACK_ILP64"),
                .define("GGML_USE_CPU_REPACK"),
                .define("WHISPER_VERSION", to: "\"1.9.6\""),
            ],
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
