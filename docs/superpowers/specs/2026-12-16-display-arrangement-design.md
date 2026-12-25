# Display arrangement popup from the island

## Intent and why

When an external display connects (AirPlay, USB-C, HDMI), the user has to go
hunting in System Settings > Displays to find out where macOS put it and to
arrange it relative to the built-in screen. That's buried several menus deep
for something that happens often — any time a monitor at a desk, a
projector, or an AirPlay TV connects. Vorssaint already surfaces other
system events (accessory connect, brightness, downloads) as quick popups
from the island; display connection should work the same way, with the
popup itself showing a draggable mini arrangement map instead of just a
status line.

## Goals

- On every new display connection, show a popup from the island with a
  mini map of all current screens, each labeled with its real name.
- Dragging a screen in the popup actually repositions it (left/right/above
  the built-in screen, or anywhere else), live, the same effect as System
  Settings' own Arrangement pane.
- The popup auto-dismisses after a countdown; the user can instead drag to
  rearrange, or just let it disappear and keep whatever macOS already did.
- The countdown pauses the moment the pointer enters the popup or a drag
  starts, and resumes after.
- The countdown's length (including an "off" / always-manual option) is a
  setting alongside the island's other toggles.
- The popup is reachable at any time by clicking the island, not only at
  the moment of connection.
- A given display (identified by name + vendor/model/serial, so two
  identical monitors aren't confused) can be put on a quiet list that
  suppresses the automatic popup for it — for displays that never move,
  like a desk at home or at work. Clicking the island still reaches the
  popup for a quiet display; only the automatic pop is suppressed.

## Non-goals

- No attempt to decide whether an arrangement "needs" changing by comparing
  against a remembered position. (Discussed and dropped — see Approaches.)
  Every new connection pops up, unless the display is on the quiet list.
- No popup on disconnect. Only a new display appearing triggers it.
- No saved arrangement is restored automatically on reconnect; the user
  arranges it fresh (or leaves it) each time, same as macOS does today.

## Anti-goals

- Must not become one more thing to dismiss every time a known, already
  well-behaved monitor connects — that's what the quiet list is for.
- Must not fight the user while they're mid-drag (no closing under them).

## Constraints

- The app is not sandboxed, so `CGConfigureDisplayOrigin` (the same public
  API System Settings uses) is available with no extra entitlement.
- Display name and identity have to come from public APIs only:
  `NSScreen.localizedName` for the label, `CGDisplayVendorNumber` /
  `CGDisplayModelNumber` / `CGDisplaySerialNumber` for the identity used by
  the quiet list and for telling apart two identical monitors.

## Approaches considered

**Where the popup lives:** a new section in the island's existing module
system (Mixer, Files, Tools, etc. already work this way — same expand
window, same host), versus a standalone floating panel like the brightness
OSD. Decided: build it as a module (see prior discussion) — it reuses the
open/close/hover-pause machinery already built for the other sections
instead of re-implementing it.

**How to decide a popup is warranted:** considered remembering each
display's last position and only popping up when the live arrangement
doesn't match it. Dropped — telling a reconnected "old" display from a
coincidentally similar "new" one reliably isn't worth the complexity it
adds. Simpler rule instead: pop up on every new connection, let the
countdown make repeat occurrences cheap to ignore, and let the quiet list
handle displays where even that's one too many.

## Decided (the builder's job is to follow these, not re-decide them)

- New `NotchEvent`/module pair, e.g. `.display`, following the existing
  pattern in `NotchSupport.swift` (`NotchEvent`, `NotchModule`,
  `routes(_:)`), gated by a new `AppFeature` flag and a Settings toggle
  next to the island's other options.
- Detection: diff the active display list (`NSScreen.screens` /
  `CGGetActiveDisplayList`) on the existing screen-parameters-changed
  notification already used elsewhere in the codebase (see
  `BrightnessService.swift`, `NotchLockScreenService.swift` for the
  pattern). A display identity not seen in the previous snapshot is "new."
- Identity: `vendorNumber:modelNumber:serialNumber` from the
  `CGDisplay*Number` calls; fall back to `NSScreen.localizedName` alone
  only when a serial isn't available (some AirPlay/virtual displays report
  none), accepting that such displays can't be told apart from an
  identical one.
- On a new connection whose identity isn't on the quiet list: open the
  `.display` module directly (skip the compact-banner-then-click step the
  other events use — the whole point here is the map is usable
  immediately), and start the countdown. This auto-open does **not** take
  keyboard focus (`takeFocus: false`, matching the existing non-intrusive
  open precedent in `NotchService`) — connecting a display mid-presentation
  must not yank focus from whatever app is frontmost. Clicking the island
  to reopen manually behaves the same way: no focus steal either.
- If another new display connects while `.display` is already open (auto-
  triggered or reopened by click), fold it into the same open map rather
  than closing and reopening — it updates in place and the countdown
  restarts.
- Repositioning: `CGBeginDisplayConfiguration` /
  `CGConfigureDisplayOrigin` / `CGCompleteDisplayConfiguration`, applied
  live as a screen is dragged (or on drop — builder's call for feel,
  matching what System Settings does).
- Countdown: reuse the existing notice dismiss-timer/hover-pause mechanism
  already in `NotchService` (see `BrightnessOSD`/notice hover handling)
  rather than building a second one. "Pauses on hover, resumes after" means
  what that existing mechanism already does: cancel on hover-in, and on
  hover-out reschedule the *full* duration rather than a remaining partial
  count — no need for a separate resume-from-where-it-left-off state.
  Duration stored as a `DefaultsKey`,
  editable in the island's settings; an explicit "off" value disables
  auto-dismiss for anyone who always wants to confirm by hand.
- Quiet list: stored as an array of identity strings in `UserDefaults`
  (same style as other list-shaped settings in this codebase, e.g.
  `mixerAppArrangement`). Add-to-quiet-list affordance lives in the popup
  itself (e.g. a small "don't auto-show for this one" control per screen);
  manage/remove it from Settings.
- Manual reopen: clicking the island always opens `.display` with the
  current live layout, countdown included, regardless of quiet-list status
  — matching how the other modules already reopen on click.

## Left to the builder

- Exact visual layout of the mini map (scaled rectangles by screen bounds,
  snapping/collision behavior while dragging) — match System Settings'
  Arrangement pane feel, but it doesn't need to be pixel-identical.
- Whether repositioning applies live while dragging or only on drop.
- Behavior for more than one new display connecting at once, and for a
  display that reports no usable serial (treat as un-quiet-listable, or
  key the quiet list off name alone for those — builder's call, document
  whichever is chosen).
- Clamshell/mirrored-display edge cases: a mirrored display has no
  independent position, so it shouldn't appear as a draggable tile in the
  map.
- Test coverage for the identity/diffing logic and the countdown
  pause/resume rules, following this codebase's existing pattern of
  logic-as-pure-functions with a `*Tests.swift` file (see
  `DisplayRestorationTests.swift`, `NotchScreenRefreshTests.swift` for the
  shape).
