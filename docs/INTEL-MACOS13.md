# Intel Macs and macOS 13

The source builds and runs on Intel Macs and on macOS 13.3 and later. It was
adapted on a MacBook Pro 15-inch 2017 (MacBookPro14,3) with macOS 13.7.8 and
Swift 5.9.2. `./build.sh` builds for the Mac it runs on.

## How it works

- `Sources/Vorssaint/Compatibility` holds stand-ins for what macOS 13 lacks.
  They hand over to the system's own version on macOS 14 and later.
- CPU and GPU temperatures and system power use the Intel sensor names and
  formats.

## What differs

- **Updates.** The project's releases are for Apple Silicon only, so an Intel
  build ignores them. To update, merge the project's changes and build again.
- **Fan Control** is unavailable on Intel models without per-fan mode keys, such
  as the one above. Fan speeds are still shown.
- **On macOS 13**, the per-app volume mixer and the live equalizer are
  unavailable (they need macOS 14.4), some icons use older equivalents, and a
  few decorative animations are left out.
