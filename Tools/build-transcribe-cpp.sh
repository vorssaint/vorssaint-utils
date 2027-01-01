#!/bin/zsh
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Vorssaint

# Compiles vendored transcribe.cpp and its ggml (CPU with Accelerate, Metal with the kernel
# sources embedded) into <output dir>/libTranscribeCpp.a, reusing objects while inputs are
# unchanged. Sources/TranscribeCpp/vendor/VENDORED.md says what is vendored and why.
set -euo pipefail
SCRIPT="${0:A}"
cd "${SCRIPT:h}/.."

SDK="$1"; TARGET="$2"; OUT="$3"
ROOT="Sources/TranscribeCpp"; VENDOR="$ROOT/vendor/transcribe.cpp"; GGML="$VENDOR/ggml"; LIB="$VENDOR/src"
LIBRARY="$OUT/libTranscribeCpp.a"
TRANSCRIBE_COMMIT="fcdf11c"
mkdir -p "$OUT/objects" "$OUT/metal"

# What transcribe.cpp's CMake sets on Apple silicon: ggml's own BLAS backend off, llamafile's
# CPU matmul on, Metal with the embedded library, and Accelerate for the host decoders.
COMMON=(-O3 -target "$TARGET" -isysroot "$SDK" -fno-common -DNDEBUG
    -D_XOPEN_SOURCE=600 -D_DARWIN_C_SOURCE -DGGML_SCHED_MAX_COPIES=4
    -DGGML_USE_CPU -DGGML_USE_METAL
    -I "$ROOT/config" -I "$GGML/include" -I "$GGML/src")
CPU_DEFINES=(-I "$GGML/src/ggml-cpu" -DGGML_USE_ACCELERATE -DACCELERATE_NEW_LAPACK
    -DACCELERATE_LAPACK_ILP64 -DGGML_USE_CPU_REPACK -DGGML_USE_LLAMAFILE)
TRANSCRIBE_DEFINES=(-I "$VENDOR/include" -I "$LIB" -DTRANSCRIBE_BUILD -DTRANSCRIBE_STATIC
    "-DTRANSCRIBE_COMMIT=\"$TRANSCRIBE_COMMIT\"" -DTRANSCRIBE_HAS_METAL=1 -DTRANSCRIBE_HAS_BLAS=1
    -DACCELERATE_NEW_LAPACK
    -DMINIZ_NO_INFLATE_APIS -DMINIZ_NO_STDIO -DMINIZ_NO_TIME -DMINIZ_NO_ZLIB_COMPATIBLE_NAMES)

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
    "$GGML/src/ggml-cpu/llamafile/sgemm.cpp|cxx|cpu"
    "$GGML/src/ggml-metal/ggml-metal.cpp|cxx|metal" "$GGML/src/ggml-metal/ggml-metal-device.m|objc|metal"
    "$GGML/src/ggml-metal/ggml-metal-device.cpp|cxx|metal" "$GGML/src/ggml-metal/ggml-metal-common.cpp|cxx|metal"
    "$GGML/src/ggml-metal/ggml-metal-context.m|objc|metal" "$GGML/src/ggml-metal/ggml-metal-fusion.cpp|cxx|metal"
    "$GGML/src/ggml-metal/ggml-metal-ops.cpp|cxx|metal" "$GGML/src/ggml-metal/ggml-metal-tuning.cpp|cxx|metal"
    "$LIB/third_party/miniz/miniz.c|c|miniz"
    "$ROOT/TranscribeCppBridge.cpp|cxx|bridge"
)
# transcribe.cpp's own sources, in the order of its src/CMakeLists.txt.
TRANSCRIBE_SOURCES=(
    transcribe.cpp transcribe-asr.cpp transcribe-diarize.cpp transcribe-langid.cpp transcribe-vad.cpp
    transcribe-turn.cpp transcribe-loader.cpp transcribe-arch.cpp transcribe-meta.cpp
    transcribe-kaldi-fbank.cpp transcribe-mel.cpp transcribe-model.cpp transcribe-tokenizer.cpp
    transcribe-prompting.cpp transcribe-phrase-boost.cpp transcribe-unicode.cpp
    transcribe-unicode-data.cpp transcribe-debug.cpp transcribe-env.cpp transcribe-flash-policy.cpp
    transcribe-backend.cpp transcribe-load-common.cpp transcribe-mmap.cpp transcribe-weights-util.cpp
    transcribe-bin-loader.cpp transcribe-batch-util.cpp
    conformer/conformer.cpp sanm/sanm.cpp causal_lm/causal_lm.cpp granite_conformer/shaw_attn.cpp
    arch/parakeet/{model,longform,multitalker,capabilities,weights,encoder,decoder}.cpp
    arch/cohere/{model,capabilities,weights,encoder,decoder}.cpp
    arch/cohere_v2/{model,capabilities,weights,encoder,decoder,longform,text,align}.cpp
    arch/canary/{model,capabilities,weights,encoder,decoder}.cpp
    arch/qwen3_asr/{model,capabilities,weights,encoder,decoder}.cpp
    arch/moss/{model,capabilities,diarize,weights,encoder,decoder}.cpp
    arch/sortformer/{model,stream,weights}.cpp
    arch/nemotron3_diar/{model,stream,weights}.cpp
    arch/ecapa_tdnn/{graph,model,weights}.cpp
    arch/silero_vad/{decoder,encoder,model,weights}.cpp
    arch/smart_turn/model.cpp
    arch/sava/{graph,model,weights}.cpp
    arch/voxtral/{model,capabilities,weights,encoder,decoder}.cpp
    arch/voxtral_realtime/{model,capabilities,weights,encoder,decoder}.cpp
    arch/canary_qwen/{model,capabilities,weights,encoder,decoder}.cpp
    arch/whisper/{model,capabilities,weights,encoder,decoder,bin_load,public}.cpp
    arch/moonshine/{model,capabilities,weights,encoder,decoder}.cpp
    arch/moonshine_streaming/{model,capabilities,weights,encoder,decoder}.cpp
    arch/sensevoice/{model,capabilities,weights,encoder}.cpp
    arch/funasr_nano/{model,capabilities,weights,encoder,decoder,adaptor}.cpp
    arch/gigaam/{model,capabilities,weights,encoder,decoder,mel}.cpp
    arch/granite/{model,diarize,capabilities,weights,encoder,projector,decoder}.cpp
    arch/granite5_ctc/{model,capabilities,weights,encoder,decoder}.cpp
    arch/granite_nar/{model,capabilities,weights,encoder,projector,decoder}.cpp
    arch/medasr/{model,capabilities,weights,encoder}.cpp
)
for source in "${TRANSCRIBE_SOURCES[@]}"; do SOURCES+=("$LIB/$source|cxx|transcribe"); done

METAL_KERNELS=(fa_aux fa_f16 fa_f32 fa_q4_0 fa_q4_1 fa_q5_0 fa_q5_1 fa_q8_0 fa_tensor
    fa_vec_f16 fa_vec_f32 fa_vec_q4_0 fa_vec_q4_1 fa_vec_q5_0 fa_vec_q5_1 fa_vec_q8_0
    mul_mv mul_mv_mma mul_mm mul_mm_tensor quantize softmax norm unary binbcast reduce tri ssm wkv
    gated_delta_net solve_tri rope conv upscale argsort pool misc)

# Any header, kernel, flag or script change rebuilds everything; a changed source file
# rebuilds just its object.
STAMP="$OUT/inputs.stamp"
SIGNATURE="$({
    print -r -- "$SDK $TARGET"
    cat "$SCRIPT"
    find "$ROOT" -type f \( -name '*.h' -o -name '*.inc' -o -name '*.metal' \) -print0 | sort -z | xargs -0 stat -f '%N %m %z'
} | shasum -a 256 | awk '{print $1}')"
if [[ ! -f "$STAMP" || "$(cat "$STAMP")" != "$SIGNATURE" ]]; then
    rm -rf "$OUT/objects" "$OUT/metal" "$LIBRARY"
    mkdir -p "$OUT/objects" "$OUT/metal"
fi

OBJECTS=(); PENDING=()
for entry in "${SOURCES[@]}"; do
    IFS='|' read -r source language group <<< "$entry"
    [[ -f "$source" ]] || { echo "transcribe.cpp source missing: $source" >&2; exit 1; }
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

if (( ${#PENDING} == 0 )) && [[ -f "$LIBRARY" ]]; then
    echo "  transcribe.cpp up to date"; exit 0
fi

echo "  compiling ${#PENDING} transcribe.cpp sources…"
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
            cpu)        FLAGS+=("${CPU_DEFINES[@]}") ;;
            metal)      FLAGS+=(-DGGML_METAL_EMBED_LIBRARY) ;;
            transcribe) FLAGS+=("${TRANSCRIBE_DEFINES[@]}") ;;
            miniz)      FLAGS+=("${TRANSCRIBE_DEFINES[@]}" -w) ;;
            bridge)     FLAGS+=("${TRANSCRIBE_DEFINES[@]}" -Wall -Wextra) ;;
        esac
        # Reproduces torch's float arithmetic bit for bit, so no fused multiply-adds.
        [[ "$source" == */nemotron3_diar/stream.cpp ]] && FLAGS+=(-ffp-contract=off)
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
    echo "transcribe.cpp did not compile cleanly" >&2; rm -f "$LIBRARY"; exit 1
fi

rm -f "$LIBRARY"
xcrun libtool -static -no_warning_for_no_symbols -o "$LIBRARY" "${OBJECTS[@]}"
print -r -- "$SIGNATURE" > "$STAMP"
echo "  transcribe.cpp ready"
