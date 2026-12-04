#!/bin/zsh
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Vorssaint
set -euo pipefail
cd "$(dirname "$0")/.."
VORSSAINT_AUDIO_COMPAT_TMP=$(mktemp -d)
trap 'rm -rf "$VORSSAINT_AUDIO_COMPAT_TMP"' EXIT
xcrun clang -Werror -Wno-unused-function -fno-modules \
    Tests/Fixtures/AirPodsVirtualVolumeCompatChecks.m \
    -framework AudioToolbox -framework Foundation -o "$VORSSAINT_AUDIO_COMPAT_TMP/check"
"$VORSSAINT_AUDIO_COMPAT_TMP/check"
