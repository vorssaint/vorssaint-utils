# FluidAudio (vendored subset)

Speech-to-text from [FluidAudio](https://github.com/FluidInference/FluidAudio), used by Voice Typing's
"High accuracy (Parakeet)" mode to run NVIDIA Parakeet TDT 0.6B v2 on the Apple Neural Engine.

- Upstream commit: `16780f04d2ece24f67d0fc00efccd0296491c1a8`
- License: Apache-2.0 (see `LICENSE`). The Parakeet model weights are CC-BY-4.0 (NVIDIA) and are
  downloaded at run time, not stored here.
- Subset: `Sources/FluidAudio` without `TTS/` and `Diarizer/` (except the two TTS constant files that
  shared code names), plus `Sources/MachTaskSelfWrapper`. Built by `build.sh` into a static library
  with the `TTS` and `Diarizer` flags off.
- To update: copy the same subset from a newer upstream commit and update the commit above.
