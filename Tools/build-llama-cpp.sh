#!/bin/zsh
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Vorssaint

# Compiles vendored llama.cpp (CPU/Accelerate, BLAS/Accelerate, Metal with embedded kernels)
# and Sources/LlamaCpp/vorssaint-llm.cpp into the standalone helper <output dir>/vorssaint-llm,
# reusing objects while inputs are unchanged. The helper is its own process: its ggml must
# never be linked into the app next to the speech engine's.
set -euo pipefail
SCRIPT="${0:A}"
cd "${SCRIPT:h}/.."

SDK="$1"; TARGET="$2"; OUT="$3"
ROOT="Sources/LlamaCpp"; VENDOR="$ROOT/vendor/llama.cpp"; GGML="$VENDOR/ggml"
HELPER="$OUT/vorssaint-llm"
mkdir -p "$OUT/objects" "$OUT/metal"

COMMON=(-O3 -target "$TARGET" -isysroot "$SDK" -fno-common -DNDEBUG
    -D_XOPEN_SOURCE=600 -D_DARWIN_C_SOURCE -DGGML_SCHED_MAX_COPIES=4
    -DGGML_USE_CPU -DGGML_USE_BLAS -DGGML_USE_METAL
    -I "$ROOT/config" -I "$GGML/include" -I "$GGML/src")
CPU_DEFINES=(-I "$GGML/src/ggml-cpu" -DGGML_USE_ACCELERATE -DACCELERATE_NEW_LAPACK
    -DACCELERATE_LAPACK_ILP64 -DGGML_USE_CPU_REPACK)
BLAS_DEFINES=(-DGGML_BLAS_USE_ACCELERATE -DACCELERATE_NEW_LAPACK -DACCELERATE_LAPACK_ILP64)
LLAMA_DEFINES=(-I "$VENDOR/include" -I "$VENDOR/src")
HELPER_DEFINES=(-I "$VENDOR/include" -I "$VENDOR/vendor" -Wall -Wextra)

SOURCES=(
    "$GGML/src/ggml.c|c|base" "$GGML/src/ggml.cpp|cxx|base" "$GGML/src/ggml-alloc.c|c|base"
    "$GGML/src/ggml-backend.cpp|cxx|base" "$GGML/src/ggml-backend-meta.cpp|cxx|base"
    "$GGML/src/ggml-opt.cpp|cxx|base" "$GGML/src/ggml-threading.cpp|cxx|base"
    "$GGML/src/ggml-quants.c|c|base" "$GGML/src/gguf.cpp|cxx|base"
    "$GGML/src/ggml-backend-dl.cpp|cxx|base" "$GGML/src/ggml-backend-reg.cpp|cxx|base"
    "$GGML/src/ggml-cpu/ggml-cpu.c|c|cpu" "$GGML/src/ggml-cpu/ggml-cpu.cpp|cxx|cpu"
    "$GGML/src/ggml-cpu/repack.cpp|cxx|cpu" "$GGML/src/ggml-cpu/hbm.cpp|cxx|cpu"
    "$GGML/src/ggml-cpu/quants.c|c|cpu" "$GGML/src/ggml-cpu/traits.cpp|cxx|cpu"
    "$GGML/src/ggml-cpu/amx/amx.cpp|cxx|cpu" "$GGML/src/ggml-cpu/amx/mmq.cpp|cxx|cpu"
    "$GGML/src/ggml-cpu/tiled/tiled.cpp|cxx|cpu" "$GGML/src/ggml-cpu/tiled/tiled-kernel.cpp|cxx|cpu"
    "$GGML/src/ggml-cpu/binary-ops.cpp|cxx|cpu" "$GGML/src/ggml-cpu/unary-ops.cpp|cxx|cpu"
    "$GGML/src/ggml-cpu/vec.cpp|cxx|cpu" "$GGML/src/ggml-cpu/ops.cpp|cxx|cpu"
    "$GGML/src/ggml-cpu/arch/arm/quants.c|c|cpu" "$GGML/src/ggml-cpu/arch/arm/repack.cpp|cxx|cpu"
    "$GGML/src/ggml-blas/ggml-blas.cpp|cxx|blas"
    "$GGML/src/ggml-metal/ggml-metal.cpp|cxx|metal" "$GGML/src/ggml-metal/ggml-metal-device.m|objc|metal"
    "$GGML/src/ggml-metal/ggml-metal-device.cpp|cxx|metal" "$GGML/src/ggml-metal/ggml-metal-common.cpp|cxx|metal"
    "$GGML/src/ggml-metal/ggml-metal-context.m|objc|metal" "$GGML/src/ggml-metal/ggml-metal-fusion.cpp|cxx|metal"
    "$GGML/src/ggml-metal/ggml-metal-ops.cpp|cxx|metal" "$GGML/src/ggml-metal/ggml-metal-tuning.cpp|cxx|metal"
    "$ROOT/vorssaint-llm.cpp|cxx|helper"
)
# llama.cpp's own sources: every file its CMake lists (the core, and src/models/*.cpp by glob).
for source in "$VENDOR"/src/*.cpp(N) "$VENDOR"/src/models/*.cpp(N); do
    SOURCES+=("$source|cxx|llama")
done

METAL_KERNELS=(fa_aux fa_f16 fa_f32 fa_q4_0 fa_q4_1 fa_q5_0 fa_q5_1 fa_q8_0 fa_tensor
    fa_vec_f16 fa_vec_f32 fa_vec_q4_0 fa_vec_q4_1 fa_vec_q5_0 fa_vec_q5_1 fa_vec_q8_0
    mul_mv mul_mv_mma mul_mm mul_mm_tensor quantize softmax norm unary binbcast reduce tri ssm wkv
    gated_delta_net solve_tri rope conv upscale argsort pool misc)

STAMP="$OUT/inputs.stamp"
SIGNATURE="$({
    print -r -- "$SDK $TARGET"
    cat "$SCRIPT"
    find "$ROOT" -type f \( -name '*.h' -o -name '*.hpp' -o -name '*.metal' \) -print0 | sort -z | xargs -0 stat -f '%N %m %z'
} | shasum -a 256 | awk '{print $1}')"
if [[ ! -f "$STAMP" || "$(cat "$STAMP")" != "$SIGNATURE" ]]; then
    rm -rf "$OUT/objects" "$OUT/metal" "$HELPER"
    mkdir -p "$OUT/objects" "$OUT/metal"
fi

OBJECTS=(); PENDING=()
for entry in "${SOURCES[@]}"; do
    IFS='|' read -r source language group <<< "$entry"
    object="$OUT/objects/${${source#$ROOT/}//\//__}.o"
    OBJECTS+=("$object")
    [[ -f "$object" && ! "$source" -nt "$object" ]] || PENDING+=("$source|$language|$group|$object")
done

KERNELS="$GGML/src/ggml-metal/kernels"
for kind in "${METAL_KERNELS[@]}"; do
    kernel="$KERNELS/$kind.metal"; embed="$OUT/metal/ggml-metal-embed-$kind.metal"
    assembly="$OUT/metal/ggml-metal-embed-$kind.s"; object="$OUT/metal/ggml-metal-embed-$kind.o"
    OBJECTS+=("$object")
    [[ -f "$object" && ! "$kernel" -nt "$object" ]] && continue
    headers=("$KERNELS/common.h")
    for inc in dequantize.h quantize.h fa_common.metal fa_vec_common.metal; do
        grep -q "#include \"${inc//./\\.}\"" "$kernel" && headers+=("$KERNELS/$inc")
    done
    cat "${headers[@]}" "$kernel" \
        | sed -e '/#include "common.h"/d' -e '/#include "dequantize.h"/d' -e '/#include "quantize.h"/d' \
              -e '/#include "fa_common.metal"/d' -e '/#include "fa_vec_common.metal"/d' -e '/#pragma once/d' \
        | sed -e "/__embed_ggml-common.h__/r $GGML/src/ggml-common.h" -e '/__embed_ggml-common.h__/d' \
        | sed -e "/#include \"ggml-metal-impl.h\"/r $GGML/src/ggml-metal/ggml-metal-impl.h" \
              -e '/#include "ggml-metal-impl.h"/d' > "$embed"
    printf '.section __DATA,__ggml_metallib\n.globl _ggml_metallib_%s_start\n_ggml_metallib_%s_start:\n.incbin "%s"\n.globl _ggml_metallib_%s_end\n_ggml_metallib_%s_end:\n' \
        "$kind" "$kind" "$PWD/$embed" "$kind" "$kind" > "$assembly"
    PENDING+=("$assembly|asm|metal|$object")
done

if (( ${#PENDING} == 0 )) && [[ -x "$HELPER" ]]; then
    echo "  llama.cpp helper up to date"; exit 0
fi

if (( ${#PENDING} > 0 )); then
    echo "  compiling ${#PENDING} llama.cpp sources…"
    JOBS="$(sysctl -n hw.logicalcpu)"; LOG_DIR="$OUT/logs"
    rm -rf "$LOG_DIR"; mkdir -p "$LOG_DIR"
    running=0; index=0
    for entry in "${PENDING[@]}"; do
        IFS='|' read -r source language group object <<< "$entry"
        index=$((index + 1))
        if [[ "$language" == "asm" ]]; then
            FLAGS=(-target "$TARGET" -isysroot "$SDK")
        else
            FLAGS=("${COMMON[@]}")
            case "$language" in
                c)    FLAGS+=(-x c -std=c11) ;;
                cxx)  FLAGS+=(-x c++ -std=c++17) ;;
                objc) FLAGS+=(-x objective-c -std=c11 -fno-objc-arc) ;;
            esac
            case "$group" in
                cpu)    FLAGS+=("${CPU_DEFINES[@]}") ;;
                blas)   FLAGS+=("${BLAS_DEFINES[@]}") ;;
                metal)  FLAGS+=(-DGGML_METAL_EMBED_LIBRARY) ;;
                llama)  FLAGS+=("${LLAMA_DEFINES[@]}") ;;
                helper) FLAGS+=("${HELPER_DEFINES[@]}") ;;
            esac
        fi
        print -r -- "$object" > "$LOG_DIR/$index.object"
        ( xcrun clang "${FLAGS[@]}" -c "$source" -o "$object" > "$LOG_DIR/$index.log" 2>&1 \
            || print -r -- "$source" >> "$LOG_DIR/failed" ) &
        running=$((running + 1))
        if (( running >= JOBS )); then wait; running=0; fi
    done
    wait

    diagnostics=0
    for log in "$LOG_DIR"/*.log(N); do
        if [[ -s "$log" ]]; then
            cat "$log" >&2; rm -f "$(cat "${log%.log}.object")"; diagnostics=1
        fi
    done
    if [[ -f "$LOG_DIR/failed" ]] || (( diagnostics )); then
        echo "llama.cpp did not compile cleanly" >&2; rm -f "$HELPER"; exit 1
    fi
fi

rm -f "$HELPER"
xcrun clang++ -target "$TARGET" -isysroot "$SDK" -Wl,-dead_strip "${OBJECTS[@]}" \
    -framework Accelerate -framework Foundation -framework Metal -o "$HELPER"
xcrun strip -x "$HELPER"
print -r -- "$SIGNATURE" > "$STAMP"
echo "  llama.cpp helper ready"
