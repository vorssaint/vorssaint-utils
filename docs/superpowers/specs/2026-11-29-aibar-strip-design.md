# AI Bar: a strip hooked to the Finder window

Status: awaiting approval. Size: small-to-medium change.

## Intent

The AI Bar opens as a floating popup. The person wants it to read as part of
the Finder window instead: a status strip hooked to the bottom edge of the
front Finder window that stays hooked while the window moves or resizes. A
setting switches between the strip and the existing popup. The strip is the
default.

## Goals

- A "Strip" or "Popup" choice in AI Bar settings; strip is the default.
- Strip mode: the panel matches the Finder window's width, touches its bottom
  edge with no gap, has square top corners and rounded bottom corners, and
  slides out from the edge when the shortcut opens it.
- It follows the window live while open (move and resize), with no lag.
- Long answers and command previews grow the strip downward, never wider.
- Popup mode behaves exactly as it does today.

## Non-goals and anti-goals

- No work while closed: no observer, no timer, no cached window. The existing
  "nothing runs until the shortcut is pressed" promise stays true.
- No new permission. Accessibility is already requested elsewhere in the app.
- Not a real child window (macOS does not allow parenting another app's window).
- It must not look broken when it cannot attach: no half-attached strip.

## Constraints

- The panel is a separate floating `NSPanel` (`AIBarService.ensurePanel`) and
  `AIBarView` has a fixed width of 580.
- Finder is asked off the main thread, because a busy Finder must not hold the
  keystroke that opened the bar.
- The key and endpoint rules from the earlier fixes are untouched.

## Approaches

- **A. Accessibility observer (chosen).** While open, an `AXObserver` on
  Finder's front window reports move, resize and close; the strip follows
  immediately and nothing runs afterwards. Needs the Accessibility permission.
  Same pattern as `WindowUseTracker`.
- **B. Poll the frame while open.** No permission, simple, but visibly lags
  during a drag and costs CPU while open. Rejected.
- **C. Child window.** Not possible across apps.

## Design

1. **Setting.** `DefaultsKey.aiBarStyle`, values `strip` (default) and `popup`,
   a picker in `AIBarSettings`, localized in all 15 languages.
2. **Tracker.** A small `AIBarWindowTracker` owned by `AIBarService`. On
   `show()` in strip mode it resolves Finder's front window through
   Accessibility (focused or main window), reads its frame, and registers
   moved / resized / destroyed notifications on that window plus
   focused-window-changed on the app. It reports frames through a callback and
   is torn down in `hide()`. It replaces the AppleScript bounds lookup, which
   is also what makes the panel jump after it appears.
3. **Placement.** One pure function maps (window frame, panel content height,
   screen) to the panel frame: x and width from the window, y just below its
   bottom edge, clamped to the screen. Popup mode keeps today's placement.
   Tested without any UI.
4. **View.** `AIBarView` takes a layout: strip uses the given width, a flat top
   edge and rounded bottom corners; popup keeps 580 and the 22pt corners.
5. **Animation.** On open the strip's height animates from zero at the window
   edge; reduced motion skips it.
6. **Fallbacks.** No Accessibility permission, no Finder window, or the window
   is closed or minimized while open: the strip becomes the popup at its usual
   position (closing the window mid-use does not close the bar). Switching to
   another Finder window re-attaches to it.
7. **Closing.** Clicking away still closes the bar, except while a command is
   running. The tracker is released with the panel.

## Left to the builder

Slide-out timing and easing, exact corner radius, how the strip is clamped on
a window taller than the screen, wording of the setting and its caption.

## Testing

Placement function (window at screen edges, tiny and huge windows, multiple
screens), setting default, localization checks for the new strings, and a
manual run in the installed developer app for the attach, follow and fallback
behaviour, since the observer needs a real Finder.
