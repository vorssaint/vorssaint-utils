# Local TTML lyrics and native rendering

Dynamic Island accepts local .lrc, .ttml and XML lyric files through **Import
lyrics…**. Import works with online lookup off and does not require an Apple
Music account, subscription, token or additional macOS account permission.

A successful import replaces the current recording's lyrics and displays the
filename. A different recording or disabling lyrics clears the imported text
and timing adjustment. Hiding the panel preserves that recording's content.
An older network response cannot overwrite a completed import.

## Timing and metadata

The decoder accepts UTF-8 and UTF-16 XML, including BOMs and encoding declarations.
Paragraph and span begin/end times retain line, word and syllable timing. Adjacent
syllables remain parts of one word; whitespace between words and explicit
`<br/>` breaks are preserved with their UTF-16 text ranges.

TTML singer agents retain stable opposite sides; group vocals center. Background
vocals use their own smaller line. Overlapping voices remain active independently.
Songwriter metadata supplies a **Written By** footer when present. Ordinary LRC
keeps line timing, and untimed or partly timed TTML is shown as plain text. Word
timing is never invented.

Imports are limited to 128 KiB and 2,000 paragraphs. The parser rejects invalid
time ranges, excessive XML complexity and declared entities; external entity
resolution is disabled. An import is associated with the current recording and
is kept in memory rather than written into the song or a lyric database.

## Native presentation

SwiftUI Canvas uses AppKit TextKit to shape and draw glyphs. Playback position
controls progressive syllable fill, word lift and sustained-word emphasis.
The base sizes are 22 pt bold for synchronized main vocals, 16 pt bold for
background vocals, 15 pt medium for untimed lyrics and 12 pt medium for credits.
Inactive synchronized lines use 93% visual scale without changing text layout.

Empty timing cues do not appear as musical-note rows. Known intros and explicit
silent intervals longer than nine seconds show three dots; LRC without an
end/blank cue does not establish an instrumental interval. Short pauses hold the
previous verse readable. Dots grow on entrance and make a continuous
grow-then-shrink pulse before vocals. Only the current interval reserves space,
and its complete slot collapses after vocals enter.

NSScrollView interpolates the clip offset toward measured lyric anchors. A new
verse starts scrolling even when its layout rectangle has not changed. The
viewport stays transparent and follows the island's existing material, blur and
Liquid Glass preference. Reduced Motion suppresses pulse/word transforms and
uses discrete updates. Paused and finished voices have no continuous animation
clock.

## Scope

Local import and the renderer do not depend on any online lyric provider.
The existing LRCLIB lookup remains available. Translation, romanization, lyric
editing, account management and pixel-identical reproduction of every version
of Music.app are outside this change.

## Validation

Run the affected checks on a supported Mac:

```sh
./build.sh --test-suite=notch --test-suite=settings
./build.sh
./build/Vorssaint --selftest
```

Parser tests use synthetic text for timestamps, Unicode ranges, explicit breaks,
duets, credits, encoding and input bounds. The real file-import callback is
tested with UTF-16 TTML and with online lookup disabled. TextKit bitmap captures
check progressive fill, wrapping and singer alignment. Viewport checks sample
actual frame changes during ordinary scrolling and indicator handoff, including
a running playback clock without root-view replacement. The capture helper's
height field uses CGFloat, matching AppKit's fitting height on CI toolchains.

The Apple Music web-token provider from the earlier PR revision is excluded.
Its previous authentication probes do not validate this local-import change.
Build/test results for the current revision are recorded in the PR verification
section. Other macOS toolchains remain unverified until their CI jobs finish.

Manual smoke checks:

- Import LRC, UTF-8 TTML, UTF-16 TTML and untimed TTML with online lookup off.
  Check the filename, timing adjustment, Unicode wrapping, duets and writer footer.
- Play through intro, ordinary verses and middle-song intervals; pause/resume,
  seek across boundaries, and hide/reopen Lyrics. Check auto-scroll, slot removal
  and preserved material with animation enabled.
- Change recording or disable lyrics while import or lookup is pending. Check
  that an old result does not reappear.
- Check Reduced Motion, minimum window width and several locales.
