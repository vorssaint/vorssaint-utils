# AI Bar Strip Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Add a Strip/Popup style setting to the AI Bar; the strip (default) is a panel hooked to the bottom edge of the front Finder window that follows it while open.

**Architecture:** Pure style and placement types in `AIBarSupport.swift` (unit-tested). An `AIBarWindowTracker` reads and observes Finder's front window through Accessibility. `AIBarService` picks the layout at `show()`, feeds tracker frames to the placement function, and falls back to the popup when it cannot attach. `AIBarView` renders either shape from a `layout` the service publishes.

**Tech Stack:** Swift 5.9, SwiftUI + AppKit (`NSPanel`), ApplicationServices (`AXObserver`), the repo's `build.sh --test-suite=utilities` harness.

**Spec:** `docs/superpowers/specs/2026-11-29-aibar-strip-design.md`

## Global Constraints

- Nothing runs while the bar is closed: no observer, no timer, no cached window (the `AIBarService` header promise).
- No new permission; Accessibility only, never prompted from the shortcut press.
- `AIBarStyle` raw values are `"strip"` (default) and `"popup"`; the defaults key is `aiBarStyle`.
- Popup mode behaves exactly as today (580pt width, 22pt corners, AppleScript Finder-bounds docking, 8pt gap, clamp 8pt to the screen).
- Strip mode: window width, flat top edge, rounded bottom corners (radius 14), top of the panel at the window's bottom edge (no gap), grows downward only.
- Every new user-facing string exists in all 15 languages (`AppLanguage.allCases`).
- Tests that touch UI-only files do not exist in the harness; `AIBarService`, `AIBarView`, `AIBarSettings` and the tracker are verified by `./build.sh --dev` (compiles) plus the manual run in Task 5.
- Commit only when the user has asked for commits; otherwise leave the work uncommitted. Commit steps below apply once they have.

## Review Focus

- A window taller than the screen, or whose bottom edge is at or below the screen bottom: the strip must stay fully on screen (it overlaps the window's bottom rather than leaving the screen).
- A Finder window on a second display, including negative coordinates: the strip uses the screen the window mostly sits on.
- The Finder window is closed or minimized while the bar is open: the bar becomes the popup, stays open, and keeps the typed request.
- Stale tracker callbacks after `hide()` (rapid open/close/open): they must never reposition a released panel or leak an observer.
- Accessibility not granted: strip mode opens as the popup immediately, with no permission dialog.

---

### Task 1: Style and placement (pure)

**Files:**
- Modify: `Sources/Vorssaint/Services/AIBar/AIBarSupport.swift`
- Modify: `Sources/Vorssaint/Core/Defaults.swift:648-651` (key) and `:1896-1899` (default)
- Test: `Tests/AIBarTests.swift`

**Interfaces:**
- Produces:
  - `enum AIBarStyle: String, CaseIterable { case strip, popup; static func resolved(_ raw: String?) -> AIBarStyle }` (unknown or nil resolves to `.strip`)
  - `DefaultsKey.aiBarStyle = "aiBarStyle"`, registered default `AIBarStyle.strip.rawValue`
  - `enum AIBarPlacement` with
    `static func stripFrame(window: NSRect, height: CGFloat, screens: [NSRect]) -> NSRect` and
    `static func popupFrame(window: NSRect?, size: NSSize, screen: NSRect) -> NSRect`

- [ ] **Step 1: Write the failing tests** in `AIBarTests.run`, under a new `// MARK: Style and placement`:
  - `AIBarStyle.resolved(nil) == .strip`, `resolved("popup") == .popup`, `resolved("strip") == .strip`, `resolved("nonsense") == .strip`.
  - `UserDefaults` registered default for `DefaultsKey.aiBarStyle` equals `"strip"` (use the same registered-defaults lookup the existing defaults tests use; find it in `Tests/` by grepping `aiBarRemoteContext`'s neighbours or `Defaults.registered`).
  - `stripFrame`, screens `[NSRect(0,0,1440,900)]`: window `(100,300,800,500)` height 120 → `(100,180,800,120)`.
  - Window bottom near the screen bottom, window `(100,40,800,500)`, height 120 → y clamps to `0`, still `x 100, width 800, height 120`.
  - Window wider than the screen, `(-200,300,2000,500)` → x `0`, width `1440`.
  - Two screens `[(0,0,1440,900), (1440,0,1920,1080)]`, window `(2000,300,800,500)` (mostly on the second) → frame lies inside the second screen; a window at `(-300,300,800,500)` straddling the left edge of the first screen → x `0`, width `500`.
  - `popupFrame(window: nil, size: (580,120), screen: (0,0,1440,900))` → origin `(430, 450+108-120 = 438)`; with window `(100,300,800,500)` → origin `(210, 300-120-8 = 172)`; window near the left edge `(0,300,300,500)` → x clamps to `8`.

- [ ] **Step 2: Run to verify failure:** `./build.sh --test-suite=utilities` → compile error (types undefined).

- [ ] **Step 3: Implement** both enums in `AIBarSupport.swift` and the defaults key/registration in `Defaults.swift`. `stripFrame` picks the screen with the largest intersection area with `window` (first screen when none intersect), intersects the window's horizontal span with it, sets `y = window.minY - height`, then clamps `y` to `screen.minY`. `popupFrame` is the body of today's `AIBarService.position` made pure (same constants: gap 8, `midY + height * 0.12 - size.height`, 8pt edge clamp).

- [ ] **Step 4: Run to verify pass:** `./build.sh --test-suite=utilities` → `utilities: OK`.

- [ ] **Step 5: Commit:** `git add Sources Tests && git commit -m "feat(aibar): add the strip style and pure placement"`

### Task 2: Setting and strings

**Files:**
- Modify: `Sources/Vorssaint/Core/AIBarStrings.swift` (struct + 15 languages)
- Modify: `Sources/Vorssaint/UI/Settings/AIBarSettings.swift`
- Test: `Tests/AIBarTests.swift`

**Interfaces:**
- Consumes: `AIBarStyle`, `DefaultsKey.aiBarStyle` (Task 1).
- Produces: `AIBarFeatureStrings.styleLabel`, `.styleStrip`, `.stylePopup`, `.styleCaption`.

- [ ] **Step 1: Write the failing test:** for every `AppLanguage`, the four strings are non-empty and contain no `%`; extend the existing per-language loop in `AIBarTests`.

- [ ] **Step 2: Run to verify failure** (`./build.sh --test-suite=utilities`; compile error).

- [ ] **Step 3: Implement** the four strings in every language (same insertion approach as the earlier `endpointMovedFormat` change: add after `apiKeyNeedsEndpoint`). English: label "Appearance", "Strip under the Finder window", "Popup", caption "The strip stays attached to the front Finder window and needs Accessibility access. Without it the popup is used." Add a `Picker(strings.styleLabel, selection: $style)` over `AIBarStyle.allCases` bound to `@AppStorage(DefaultsKey.aiBarStyle)` in a new `Section` at the top of the form, with the caption beneath.

- [ ] **Step 4: Run to verify pass:** `./build.sh --test-suite=utilities` and `./build.sh --test-suite=localization`.

- [ ] **Step 5: Commit:** `git commit -am "feat(aibar): add the style picker"` (plus `git add` for new files, none here).

### Task 3: View layout

**Files:**
- Modify: `Sources/Vorssaint/UI/AIBar/AIBarView.swift:29-43` (frame, clip, border)
- Modify: `Sources/Vorssaint/Services/AIBar/AIBarService.swift` (published `layout`)

**Interfaces:**
- Produces: `enum AIBarLayout: Equatable { case popup; case strip(width: CGFloat) }` in `AIBarSupport.swift`; `AIBarService.layout` (`@Published private(set) var layout: AIBarLayout = .popup`).
- Consumes: nothing new.

- [ ] **Step 1: Define `AIBarLayout`** next to `AIBarStyle`; add `@Published private(set) var layout` to the service with a setter method `setLayout(_:)` the later task calls.

- [ ] **Step 2: Update `AIBarView`:** width is `580` for `.popup` and the given width for `.strip`; the shape is `RoundedRectangle(cornerRadius: 22, style: .continuous)` for popup and `UnevenRoundedRectangle(topLeadingRadius: 0, bottomLeadingRadius: 14, bottomTrailingRadius: 14, topTrailingRadius: 0, style: .continuous)` for strip, used for both the clip and the border overlay (border drawn on the same shape).

- [ ] **Step 3: Compile:** `./build.sh --dev` → `✓ Bundle ready` (no UI test exists for this file).

- [ ] **Step 4: Commit:** `git commit -am "feat(aibar): lay the view out as a strip or a popup"`

### Task 4: Window tracker

**Files:**
- Create: `Sources/Vorssaint/Services/AIBar/AIBarWindowTracker.swift`
- Modify: `docs/PERMISSIONS.md` (Accessibility is also used by the AI Bar strip to follow the Finder window)

**Interfaces:**
- Produces: `final class AIBarWindowTracker { init(onChange: @escaping (NSRect?) -> Void); func start() -> Bool; func stop() }`
  - `start()` returns `false` (and registers nothing) when `AXIsProcessTrusted()` is false, Finder is not running, or it has no standard front window. On success it has already called `onChange` with the current frame.
  - `onChange` is always called on the main thread with the window frame in AppKit coordinates, or `nil` when the tracked window is closed or minimized; after a `nil` it re-attaches (and reports a frame) when Finder's focused window changes to a standard window.
  - `stop()` is idempotent, removes the observer and run-loop source, and guarantees no further `onChange` calls, including ones already queued.

- [ ] **Step 1: Implement** following `WindowUseTracker.swift:360-395`: Finder pid from `NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.finder")`; `AXUIElementSetMessagingTimeout` on the app element; front window from `kAXFocusedWindowAttribute` falling back to `kAXMainWindowAttribute`, accepted only when role is `AXWindow` and subrole `AXStandardWindow`; window notifications `kAXMovedNotification`, `kAXResizedNotification`, `kAXUIElementDestroyedNotification`, `kAXWindowMiniaturizedNotification`; app notification `kAXFocusedWindowChangedNotification`. Frame = `kAXPositionAttribute`/`kAXSizeAttribute` converted from top-left-of-primary-display to AppKit (`y = primaryHeight - (top + height)`; same flip as `AIBarService.frontFinderWindowFrame`). Use a generation counter, bumped by `start`/`stop`, that callbacks compare against so stale ones are dropped. Hold the refcon with `passRetained` and balance it in `stop()` (the `WindowUseTracker` pattern uses `passUnretained`; here the callback can race `stop()`, so retain).

- [ ] **Step 2: Compile:** `./build.sh --dev` → `✓ Bundle ready`.

- [ ] **Step 3: Commit:** `git add Sources docs && git commit -m "feat(aibar): follow the front Finder window through Accessibility"`

### Task 5: Service integration and manual verification

**Files:**
- Modify: `Sources/Vorssaint/Services/AIBar/AIBarService.swift` (`show`, `hide`, `ensurePanel`, `position`)

**Interfaces:**
- Consumes: `AIBarStyle.resolved`, `AIBarPlacement`, `AIBarLayout`, `AIBarWindowTracker` (Tasks 1, 3, 4).

- [ ] **Step 1: In `show()`:** read `AIBarStyle.resolved(UserDefaults.standard.string(forKey: DefaultsKey.aiBarStyle))`. For `.popup`, keep today's path but compute the frame with `AIBarPlacement.popupFrame` (behavior unchanged; the AppleScript lookup stays for popup only). For `.strip`, create an `AIBarWindowTracker` whose `onChange` calls a new `place(frame:)`: with a frame, `setLayout(.strip(width:))` and place with `stripFrame`; with `nil`, `setLayout(.popup)` and place with `popupFrame` (panel and typed request stay). If `start()` returns `false`, use the popup layout from the first frame. The strip's first placement animates from zero height at the window edge (`panel.setFrame(_:display:animate:)`), skipped when `NSWorkspace.shared.accessibilityDisplayShouldReduceMotion`; follow updates are not animated.
- [ ] **Step 2: In `hide()`:** `tracker?.stop()` and release it before the panel is released; reset `layout` to `.popup`.
- [ ] **Step 3: Compile and run the whole suite:** `./build.sh --dev`, then `./build.sh --test` → `TESTS OK` plus the three shell suites.
- [ ] **Step 4: Install and verify by hand** (`./build.sh --dev --install`, open the developer app, enable AI Bar, grant Accessibility). Pass criteria:
  - strip appears flush under the front Finder window at its width and follows a drag and a resize with no visible lag;
  - a long answer grows the strip downward only;
  - dragging the window so its bottom is near the screen bottom keeps the strip fully on screen;
  - closing or minimizing the Finder window turns the strip into the popup with the typed text kept; opening another Finder window while the bar is open re-attaches;
  - revoking Accessibility (or the picker set to Popup) gives today's popup, with no dialog;
  - pressing the shortcut repeatedly (open/close/open) leaves no residual CPU use (`top -pid` flat after close).
- [ ] **Step 5: Commit:** `git commit -am "feat(aibar): open as a strip hooked to the Finder window by default"`

---

## Self-review

- **Spec coverage:** setting and default (T1, T2); width, flush edge, square top, rounded bottom (T1 placement, T3 view); slide-out and reduced motion (T5); live follow (T4, T5); downward growth (T1 anchors the top edge, T3 view; verified T5); no work while closed (T4 `stop`, T5 `hide`); fallbacks incl. closed window and re-attach (T4, T5); popup unchanged (T1 `popupFrame`, T5); permissions doc (T4); testing (T1, T2, T5).
- **Deviation from the spec, flagged:** the spec said the tracker replaces the AppleScript lookup. Popup mode keeps it, because the spec also requires popup to behave exactly as today; only strip mode uses the tracker.
- **Type consistency:** `AIBarStyle`, `AIBarPlacement.stripFrame(window:height:screens:)`, `popupFrame(window:size:screen:)`, `AIBarLayout`, `AIBarWindowTracker.start() -> Bool` / `onChange: (NSRect?)` are used identically across tasks.
