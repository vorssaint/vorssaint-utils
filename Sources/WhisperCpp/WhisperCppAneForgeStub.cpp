// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint
#include "aneforge/whisper-aneforge.h"

#include <cstddef>

// whisper.cpp always references its experimental ANEForge encoder, which
// dlopen()s a dylib named by the ANEFORGE_DYLIB environment variable when
// ANEFORGE_ENCODER is set. Vorssaint never loads code from an environment
// path, so this replaces upstream's implementation with one that is never
// available. Normally nothing calls it; with ANEFORGE_ENCODER set, loading a
// model fails cleanly instead of running foreign code.

extern "C" {

struct whisper_aneforge_context *whisper_aneforge_init(const char *) {
    return nullptr;
}

void whisper_aneforge_encode(struct whisper_aneforge_context *, int64_t, int64_t,
                             const float *, float *) {}

void whisper_aneforge_free(struct whisper_aneforge_context *) {}

} // extern "C"
