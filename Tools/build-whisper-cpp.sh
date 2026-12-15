#!/bin/zsh
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Vorssaint

# Compiles the vendored whisper.cpp (Sources/WhisperCpp) into one static
# library for build.sh: whisper, ggml core, the CPU backend with Accelerate,
# the BLAS backend on Accelerate, and the Metal backend with its kernel
# sources embedded in the binary (Metal compiles them on first use, so no
# `metal` toolchain is needed at build time). Objects are reused while their
# source, the vendored headers and these flags are unchanged.
#
# Usage: Tools/build-whisper-cpp.sh <sdk path> <target triple> <output dir>
# Prints nothing on success but a status line; writes <output dir>/libWhisperCpp.a.
set -euo pipefail
SCRIPT="${0:A}"
cd "${SCRIPT:h}/.."

SDK="$1"
TARGET="$2"
OUT="$3"
ROOT="Sources/WhisperCpp"
VENDOR="$ROOT/vendor/whisper.cpp"
GGML="$VENDOR/ggml"
LIBRARY="$OUT/libWhisperCpp.a"
mkdir -p "$OUT/objects" "$OUT/metal"

# Defines ggml's CMake sets for an Apple Silicon build with GGML_NATIVE off:
# the baseline is the arm64-apple-macosx target's own (apple-m1: NEON,
# dot product, fp16), so the library runs on every Apple Silicon Mac.
COMMON=(-O3 -target "$TARGET" -isysroot "$SDK" -fno-common
    -DNDEBUG -D_XOPEN_SOURCE=600 -D_DARWIN_C_SOURCE -DGGML_SCHED_MAX_COPIES=4
    -DGGML_USE_CPU -DGGML_USE_BLAS -DGGML_USE_METAL
    -I "$ROOT/config" -I "$GGML/include" -I "$GGML/src")
C_FLAGS=(-std=c11)
CXX_FLAGS=(-std=c++17)
OBJC_FLAGS=(-std=c11 -fno-objc-arc)
CPU_DEFINES=(-I "$GGML/src/ggml-cpu" -DGGML_USE_ACCELERATE -DACCELERATE_NEW_LAPACK
    -DACCELERATE_LAPACK_ILP64 -DGGML_USE_CPU_REPACK)
BLAS_DEFINES=(-DGGML_BLAS_USE_ACCELERATE -DACCELERATE_NEW_LAPACK -DACCELERATE_LAPACK_ILP64)
METAL_DEFINES=(-DGGML_METAL_EMBED_LIBRARY)
WHISPER_DEFINES=(-I "$VENDOR/include" -I "$VENDOR/src" '-DWHISPER_VERSION="1.9.6"')

# Upstream builds without -Wall; these are the default-on diagnostics its
# sources trip under Apple clang, silenced for the vendored files only.
VENDOR_QUIET=()

# source|language|group
SOURCES=(
    "$GGML/src/ggml.c|c|base"
    "$GGML/src/ggml.cpp|cxx|base"
    "$GGML/src/ggml-alloc.c|c|base"
    "$GGML/src/ggml-backend.cpp|cxx|base"
    "$GGML/src/ggml-backend-meta.cpp|cxx|base"
    "$GGML/src/ggml-opt.cpp|cxx|base"
    "$GGML/src/ggml-threading.cpp|cxx|base"
    "$GGML/src/ggml-quants.c|c|base"
    "$GGML/src/gguf.cpp|cxx|base"
    "$GGML/src/ggml-backend-dl.cpp|cxx|base"
    "$GGML/src/ggml-backend-reg.cpp|cxx|base"
    "$GGML/src/ggml-cpu/ggml-cpu.c|c|cpu"
    "$GGML/src/ggml-cpu/ggml-cpu.cpp|cxx|cpu"
    "$GGML/src/ggml-cpu/repack.cpp|cxx|cpu"
    "$GGML/src/ggml-cpu/hbm.cpp|cxx|cpu"
    "$GGML/src/ggml-cpu/quants.c|c|cpu"
    "$GGML/src/ggml-cpu/traits.cpp|cxx|cpu"
    "$GGML/src/ggml-cpu/amx/amx.cpp|cxx|cpu"
    "$GGML/src/ggml-cpu/amx/mmq.cpp|cxx|cpu"
    "$GGML/src/ggml-cpu/tiled/tiled.cpp|cxx|cpu"
    "$GGML/src/ggml-cpu/tiled/tiled-kernel.cpp|cxx|cpu"
    "$GGML/src/ggml-cpu/binary-ops.cpp|cxx|cpu"
    "$GGML/src/ggml-cpu/unary-ops.cpp|cxx|cpu"
    "$GGML/src/ggml-cpu/vec.cpp|cxx|cpu"
    "$GGML/src/ggml-cpu/ops.cpp|cxx|cpu"
    "$GGML/src/ggml-cpu/arch/arm/quants.c|c|cpu"
    "$GGML/src/ggml-cpu/arch/arm/repack.cpp|cxx|cpu"
    "$GGML/src/ggml-blas/ggml-blas.cpp|cxx|blas"
    "$GGML/src/ggml-metal/ggml-metal.cpp|cxx|metal"
    "$GGML/src/ggml-metal/ggml-metal-device.m|objc|metal"
    "$GGML/src/ggml-metal/ggml-metal-device.cpp|cxx|metal"
    "$GGML/src/ggml-metal/ggml-metal-common.cpp|cxx|metal"
    "$GGML/src/ggml-metal/ggml-metal-context.m|objc|metal"
    "$GGML/src/ggml-metal/ggml-metal-fusion.cpp|cxx|metal"
    "$GGML/src/ggml-metal/ggml-metal-ops.cpp|cxx|metal"
    "$GGML/src/ggml-metal/ggml-metal-tuning.cpp|cxx|metal"
    "$VENDOR/src/whisper.cpp|cxx|whisper"
    "$ROOT/WhisperCppAneForgeStub.cpp|cxx|whisper"
    "$ROOT/WhisperCppBridge.cpp|cxx|bridge"
)

# Kernel sources embedded the way ggml's CMake does it (GGML_METAL_EMBED_LIBRARY):
# each kernel is flattened with the headers it includes and carried by an
# assembler stub that exports ggml_metallib_<kind>_{start,end}.
METAL_KERNELS=(fa_aux fa_f16 fa_f32 fa_q4_0 fa_q4_1 fa_q5_0 fa_q5_1 fa_q8_0 fa_tensor
    fa_vec_f16 fa_vec_f32 fa_vec_q4_0 fa_vec_q4_1 fa_vec_q5_0 fa_vec_q5_1 fa_vec_q8_0
    mul_mv mul_mv_mma mul_mm quantize softmax norm unary binbcast reduce tri ssm wkv
    gated_delta_net solve_tri rope conv upscale argsort pool misc)

# Sets FLAGS for one source.
compose_flags() {
    local language="$1" group="$2"
    FLAGS=("${COMMON[@]}" "${VENDOR_QUIET[@]}")
    case "$language" in
        c)    FLAGS+=(-x c "${C_FLAGS[@]}") ;;
        cxx)  FLAGS+=(-x c++ "${CXX_FLAGS[@]}") ;;
        objc) FLAGS+=(-x objective-c "${OBJC_FLAGS[@]}") ;;
    esac
    case "$group" in
        cpu)     FLAGS+=("${CPU_DEFINES[@]}") ;;
        blas)    FLAGS+=("${BLAS_DEFINES[@]}") ;;
        metal)   FLAGS+=("${METAL_DEFINES[@]}") ;;
        whisper) FLAGS+=("${WHISPER_DEFINES[@]}") ;;
        bridge)  FLAGS+=("${WHISPER_DEFINES[@]}" -Wall -Wextra) ;;
    esac
}

# Everything an object depends on besides its own source: every vendored
# header and this script. A change to any of them rebuilds the library.
STAMP="$OUT/inputs.stamp"
inputs_signature() {
    {
        print -r -- "$SDK $TARGET"
        cat "$SCRIPT"
        find "$ROOT" -type f \( -name '*.h' -o -name '*.metal' \) -print0 \
            | sort -z | xargs -0 stat -f '%N %m %z'
    } | shasum -a 256 | awk '{print $1}'
}
SIGNATURE="$(inputs_signature)"
if [[ ! -f "$STAMP" || "$(cat "$STAMP")" != "$SIGNATURE" ]]; then
    rm -rf "$OUT/objects" "$OUT/metal" "$LIBRARY"
    mkdir -p "$OUT/objects" "$OUT/metal"
fi

OBJECTS=()
PENDING=()
for entry in "${SOURCES[@]}"; do
    source="${entry%%|*}"
    rest="${entry#*|}"
    language="${rest%%|*}"
    group="${rest#*|}"
    object="$OUT/objects/${${source#$ROOT/}//\//__}.o"
    OBJECTS+=("$object")
    if [[ ! -f "$object" || "$source" -nt "$object" ]]; then
        PENDING+=("$source|$language|$group|$object")
    fi
done

for kind in "${METAL_KERNELS[@]}"; do
    kernel="$GGML/src/ggml-metal/kernels/$kind.metal"
    embed="$OUT/metal/ggml-metal-embed-$kind.metal"
    assembly="$OUT/metal/ggml-metal-embed-$kind.s"
    object="$OUT/metal/ggml-metal-embed-$kind.o"
    OBJECTS+=("$object")
    [[ -f "$object" && ! "$kernel" -nt "$object" ]] && continue
    kernels="$GGML/src/ggml-metal/kernels"
    headers=("$kernels/common.h")
    grep -q '#include "dequantize\.h"' "$kernel" && headers+=("$kernels/dequantize.h")
    grep -q '#include "quantize\.h"' "$kernel" && headers+=("$kernels/quantize.h")
    grep -q '#include "fa_common\.metal"' "$kernel" && headers+=("$kernels/fa_common.metal")
    grep -q '#include "fa_vec_common\.metal"' "$kernel" && headers+=("$kernels/fa_vec_common.metal")
    cat "${headers[@]}" "$kernel" \
        | sed -e '/#include "common.h"/d' -e '/#include "dequantize.h"/d' \
              -e '/#include "quantize.h"/d' -e '/#include "fa_common.metal"/d' \
              -e '/#include "fa_vec_common.metal"/d' -e '/#pragma once/d' \
        | sed -e "/__embed_ggml-common.h__/r $GGML/src/ggml-common.h" -e '/__embed_ggml-common.h__/d' \
        | sed -e "/#include \"ggml-metal-impl.h\"/r $GGML/src/ggml-metal/ggml-metal-impl.h" \
              -e '/#include "ggml-metal-impl.h"/d' > "$embed"
    {
        print -r -- ".section __DATA,__ggml_metallib"
        print -r -- ".globl _ggml_metallib_${kind}_start"
        print -r -- "_ggml_metallib_${kind}_start:"
        print -r -- ".incbin \"$PWD/$embed\""
        print -r -- ".globl _ggml_metallib_${kind}_end"
        print -r -- "_ggml_metallib_${kind}_end:"
    } > "$assembly"
    PENDING+=("$assembly|asm|metal|$object")
done

if (( ${#PENDING} == 0 )) && [[ -f "$LIBRARY" ]]; then
    echo "  whisper.cpp up to date"
    exit 0
fi

echo "  compiling ${#PENDING} whisper.cpp sources…"
JOBS="$(sysctl -n hw.logicalcpu)"
LOG_DIR="$OUT/logs"
rm -rf "$LOG_DIR"
mkdir -p "$LOG_DIR"
running=0
index=0
for entry in "${PENDING[@]}"; do
    source="${entry%%|*}"
    rest="${entry#*|}"
    language="${rest%%|*}"
    rest="${rest#*|}"
    group="${rest%%|*}"
    object="${rest#*|}"
    index=$((index + 1))
    if [[ "$language" == "asm" ]]; then
        FLAGS=(-target "$TARGET" -isysroot "$SDK")
    else
        compose_flags "$language" "$group"
    fi
    print -r -- "$object" > "$LOG_DIR/$index.object"
    ( xcrun clang "${FLAGS[@]}" -c "$source" -o "$object" > "$LOG_DIR/$index.log" 2>&1 \
        || print -r -- "$source" >> "$LOG_DIR/failed" ) &
    running=$((running + 1))
    if (( running >= JOBS )); then
        wait
        running=0
    fi
done
wait

# Builds must stay warning-free, so any diagnostic fails the build, and the
# object that produced it is dropped so the next build reports it again.
diagnostics=0
for log in "$LOG_DIR"/*.log(N); do
    if [[ -s "$log" ]]; then
        cat "$log" >&2
        rm -f "$(cat "${log%.log}.object")"
        diagnostics=1
    fi
done
if [[ -f "$LOG_DIR/failed" ]] || (( diagnostics )); then
    echo "whisper.cpp did not compile cleanly" >&2
    rm -f "$LIBRARY"
    exit 1
fi

rm -f "$LIBRARY"
xcrun libtool -static -no_warning_for_no_symbols -o "$LIBRARY" "${OBJECTS[@]}"
print -r -- "$SIGNATURE" > "$STAMP"
echo "  whisper.cpp ready"
