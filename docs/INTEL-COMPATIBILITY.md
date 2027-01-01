# Intel and macOS 15 Sequoia compatibility

Vorssaint builds and runs natively on Intel Macs (`x86_64`) as well as Apple
Silicon Macs (`arm64`). Intel support uses the same source and feature set; the
differences are build selection, SDK guards for newer SwiftUI APIs and Intel
SMC sensor families.

## What you need

- An Intel Mac (`x86_64`) or an Apple Silicon Mac (`arm64`).
- macOS 14 Sonoma or newer. Intel development and validation target macOS 15
  Sequoia with the macOS 15 SDK.
- The Xcode Command Line Tools.

## Building

`build.sh` selects the host architecture by default. On an Intel Mac it builds
an `x86_64` app; on an Apple Silicon Mac it builds an `arm64` app.

| Variable | Purpose |
| --- | --- |
| `VORSSAINT_TARGET` | Explicit Swift target, for example `x86_64-apple-macosx14.0` or `arm64-apple-macosx14.0`. |
| `VORSSAINT_UNIVERSAL` | Set to `1` to build a universal app with both `arm64` and `x86_64` slices. Ignored when `VORSSAINT_TARGET` is set. Release builds set this explicitly. |
| `VORSSAINT_BUILD_JOBS` | Swift compilation workers for each slice. The default is `2`, which keeps optimized Intel builds inside a conservative memory budget. |

Examples:

```sh
./build.sh                                      # native host architecture
VORSSAINT_TARGET=x86_64-apple-macosx14.0 ./build.sh
VORSSAINT_TARGET=x86_64-apple-macosx14.0 ./build.sh --test
VORSSAINT_UNIVERSAL=1 ./build.sh                # arm64 + x86_64
```

A release build compiles each target slice in a loop: the main app, the Finder
New File extension, the protected fan helper and the Now Playing adapter. When
`VORSSAINT_UNIVERSAL=1` is set, `lipo` joins each product's slices into one
universal binary.

Optimized builds compile through an output file map under
`build/objects/<product>/<arch>/<configuration>`. On a long Intel link, the
Swift driver's temporary object directory can be removed before linking and
lose the whole build; keeping objects in `build/objects` avoids that and keeps
the next build incremental. The C recorder GIF codec objects are built per
architecture as well.

## SDK selection and Liquid Glass guards

A Sequoia Mac can have newer Command Line Tools SDKs installed. Compiling
against a newer SDK would expose SwiftUI APIs that do not exist on macOS 15,
so `build.sh` chooses the SDK from the host and the explicit toolchain:

- `DEVELOPER_DIR`, when set, stays authoritative.
- On macOS 26 or newer with the pinned SDK present, it uses `MacOSX26.sdk`.
- On macOS 15 or newer with the Sequoia SDK present, it uses `MacOSX15.sdk`.
- Otherwise it uses the default `xcrun` SDK.

The macOS 26 Liquid Glass APIs and their SwiftUI macros exist only in the macOS
26 SDK. The Swift 6.2 compiler makes `compiler(>=6.2)` true even when it builds
against the Sequoia SDK, so that check does not prove the APIs exist. The build
script sets `VORSSAINT_HAS_MACOS26_SDK` only when the selected SDK is version 26
or newer. Sources guard Liquid Glass call sites with
`#if VORSSAINT_HAS_MACOS26_SDK` in the mixer, Dynamic Island, settings, radial
menu, shared UI and related views. Sequoia builds keep the non-glass rendering
path; macOS 26 builds keep the glass path.

## Intel temperature sensors and fan control

Intel Macs use different AppleSMC key families:

- Intel CPU sensors commonly use `TC…`. `TemperatureSensorSelector` treats
  `TC…` as CPU only on the generic (Intel) platform, so Apple Silicon mappings
  for `Tp…`, `Te…` and Apple M3 `Tf…` keys do not widen.
- GPU sensors include both `Tg…` and the capitalized `TG…` family through
  `TemperatureSensorSelector.isGPUTemperatureKey(_:)`.
- Battery sensors remain `TB0T` through `TB2T`.

`SystemMonitor`, `FanControlHardware`, `SelfTest` and `--sensors` use these
selectors. When a platform has a known CPU core set, the fallback CPU key list
is left empty so Intel auxiliary sensors do not mix into Apple Silicon core
readings.

Recorder codec selection stays on upstream's runtime HEVC probe
(`RecorderWriter.hevcEncodes`); Intel builds do not restore an architecture-based
codec switch.

## Update safety

A universal release can update either architecture. An ARM-only bundle must
never replace a running Intel installation, and an Intel-only bundle must not
replace an Apple Silicon installation. `UpdateInstallerSupport` checks the
staged app's executable with `lipo -archs` against the host architecture
(`i386` maps to `x86_64`) before swapping bundles. A mismatch reports the
`fail-architecture` marker and keeps the installed app.

The release workflow builds with `VORSSAINT_UNIVERSAL=1` so published DMGs
contain both slices.

## Tests and CI

- `Tests/MetricsFeatureTests.swift` checks Intel CPU and GPU key recognition
  without changing Apple Silicon mappings.
- `Tests/FanControlHardwareTests.swift` matches the production GPU selector in
  its generated fixture.
- `Tests/UpdateFeatureTests.swift` checks universal and ARM-only update
  architecture decisions and the installer's `lipo -archs` guard.
- `.github/workflows/ci.yml` adds an `intel-sequoia` job on macOS 15 that
  cross-compiles `x86_64`, runs the test binary under Rosetta and runs the
  app self-test.

## Validation on an Intel Mac

These results were recorded on an Intel Mac running macOS 15.8.3 with Swift
6.2.4, building against `MacOSX15.sdk` for `x86_64-apple-macosx14.0` at
Vorssaint 3.4.7:

- Full test suite: 147,157 checks, 147,155 passed. The two failures were
  wall-clock deadlines, not functional assertions: one Retina screenshot
  matching check exceeded one second under full-suite load and passed when the
  screenshots suite ran alone (2,069 checks); the recorder export regression
  exceeded its 300-second deadline and all 1,729 recorder checks passed when
  the recorder suite ran alone.
- Release build succeeded with `MacOSX15.sdk`; the main app, fan helper, Now
  Playing dylib and Finder New File extension all report `x86_64`.
- `codesign --verify --deep --strict` and `Vorssaint --selftest` passed for the
  staged and installed bundles.
- The staged and installed apps stayed alive as launchd children with stable
  memory, no crash reports and a clean termination.

These checks cover compilation, unit behavior, signatures and process health.
They do not replace manual testing of every UI surface or hardware feature on
an Intel Mac.

## Integrating a new upstream release

1. Fetch the upstream tag and merge it into the fork's `main` without flattening
   history.
2. Resolve overlaps in favor of both the upstream feature and the Intel guard:
   keep `#if VORSSAINT_HAS_MACOS26_SDK` in SwiftUI glass sites and keep the
   per-architecture loop in `build.sh` for every bundled product, including
   new executables added upstream.
3. Confirm the host and target architecture selection, Sequoia SDK selection,
   Intel sensor selectors, updater architecture check and
   `VORSSAINT_UNIVERSAL=1` release path are still present.
4. Run `zsh -n build.sh`, the full test suite, then the Intel release build,
   signature check and self-test before installing.
