# Display Arrangement Popup Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** When a new external display connects, the island auto-opens a draggable arrangement map (named tiles, live repositioning), auto-dismisses on a configurable countdown, and is reachable any time by clicking the island.

**Architecture:** A new `.displays` entry in the existing `NotchModule`/`AppFeature` system (same plumbing as Mixer, Files, Timer, etc. — one more destination the island can open). A dedicated `NotchDisplayArrangementService` watches for screen-configuration changes, diffs display identities to find new connections, and drives `NotchService.shared.open(.displays, pinned: true, takeFocus: false)`. All identity, diffing, quiet-list, layout-geometry, and countdown-scheduling decisions are pure functions in one support file, unit-tested the way `LidBrightnessRestore.swift`/`LidBrightnessRestoreTests.swift` already do it in this codebase; the service and SwiftUI view are thin wiring around them.

**Tech Stack:** Swift, AppKit/SwiftUI, CoreGraphics (`CGDisplayVendorNumber`/`ModelNumber`/`SerialNumber`, `CGBeginDisplayConfiguration`/`CGConfigureDisplayOrigin`/`CGCompleteDisplayConfiguration`), the existing custom `TestSuite` test harness (`Tests/TestSuite.swift`).

**Spec:** `docs/superpowers/specs/2026-12-16-display-arrangement-design.md`

## Global Constraints

- App is not sandboxed; `CGConfigureDisplayOrigin` needs no extra entitlement.
- Display label: `NSScreen.localizedName`. Identity: `CGDisplayVendorNumber` / `CGDisplayModelNumber` / `CGDisplaySerialNumber`, falling back to name alone when serial is 0 (unavailable).
- Auto-popup and manual-reopen both call `open(.displays, pinned: true, takeFocus: false)` — never takes keyboard focus.
- Countdown pauses (cancels) the instant the pointer enters the popup or a drag starts; on pointer-exit/drag-end it reschedules the **full** duration, not a partial remainder.
- A new connection while `.displays` is already open folds into the same open map and restarts the countdown, rather than closing/reopening.
- No popup on disconnect. No remembered-position comparison. Pop up on every new connection except identities on the quiet list.
- Quiet list stores `vendor:model:serial` (or the display name alone when no serial), one entry per display, comma-joined like `notchHiddenModules`/`notchModuleOrder` already are in `Defaults.swift`.

## Review Focus

- Two identical monitors (same vendor/model, different serial) connect at once — each must be its own tile with its own quiet-list entry, never collapsed into one.
- A display with no EDID serial (serial reads 0, as some AirPlay/virtual displays do) — the name-only fallback identity must not silently make every no-serial display "the same" quiet-listed display forever.
- The countdown must never fire while the pointer is inside the popup or a drag is in progress — reusable as a pure decision, not a live-timer race.
- A mirrored display (`CGDisplayMirrorsDisplay(_:) != 0`) has no independent position and must not appear as a draggable tile.
- A new display connects while the island is already expanded on something unrelated (Mixer, Files, …) — the auto-popup must not interrupt that; it updates its data quietly and waits for the next manual open.

---

## Task 1: Pure arrangement logic

**Files:**
- Create: `Sources/Vorssaint/Services/Display/DisplayArrangementSupport.swift`
- Create: `Tests/DisplayArrangementTests.swift`
- Modify: `Tests/MetricsTests.swift` (register the new suite)

**Interfaces:**
- Produces (consumed by Task 3):
  - `struct DisplayIdentity: Hashable { let key: String }`
  - `static func identity(vendor: UInt32, model: UInt32, serial: UInt32, name: String) -> DisplayIdentity`
  - `static func newlyConnected(previous: Set<DisplayIdentity>, current: Set<DisplayIdentity>) -> Set<DisplayIdentity>`
  - `static func parseQuietList(_ stored: String) -> Set<String>`
  - `static func encodeQuietList(_ keys: Set<String>) -> String`
  - `static func isQuiet(_ identity: DisplayIdentity, quietList: Set<String>) -> Bool`
  - `struct ScreenInfo { let id: DisplayIdentity; let bounds: CGRect; let isMirrored: Bool }`
  - `static func visibleTiles(_ screens: [ScreenInfo]) -> [ScreenInfo]` (drops mirrored entries)
  - `struct ArrangementTile: Equatable { let id: DisplayIdentity; let frame: CGRect } `
  - `static func layout(_ screens: [ScreenInfo], fitting box: CGSize, padding: CGFloat) -> [ArrangementTile]`
  - `static func shouldAutoOpen(acceptsUserInteraction: Bool, expanded: Bool, currentModule: NotchModule?) -> Bool`
  - `enum CountdownAction: Equatable { case cancel, schedule(TimeInterval) }`
  - `static func countdownAction(duration: TimeInterval, hovering: Bool, dragging: Bool) -> CountdownAction?` (nil means auto-dismiss is off, i.e. `duration <= 0`)

- [ ] **Step 1: Write the failing tests**

```swift
// Tests/DisplayArrangementTests.swift
enum DisplayArrangementTests {
    static func run(_ suite: TestSuite) {
        let a = DisplayArrangementSupport.identity(vendor: 1, model: 2, serial: 100, name: "LG UltraFine")
        let b = DisplayArrangementSupport.identity(vendor: 1, model: 2, serial: 101, name: "LG UltraFine")
        suite.expect(a != b, "two identical monitors with different serials are different identities")

        let noSerial1 = DisplayArrangementSupport.identity(vendor: 0, model: 0, serial: 0, name: "AirPlay TV")
        let noSerial2 = DisplayArrangementSupport.identity(vendor: 0, model: 0, serial: 0, name: "AirPlay TV")
        suite.expect(noSerial1 == noSerial2, "two no-serial displays with the same name fall back to one identity")

        let newOnes = DisplayArrangementSupport.newlyConnected(previous: [a], current: [a, b])
        suite.expect(newOnes == [b], "newlyConnected is current minus previous")

        let quiet = DisplayArrangementSupport.parseQuietList(DisplayArrangementSupport.encodeQuietList([a.key, b.key]))
        suite.expect(quiet == [a.key, b.key], "quiet list round-trips through encode/parse")
        suite.expect(DisplayArrangementSupport.isQuiet(a, quietList: [a.key]), "a quiet-listed identity is quiet")
        suite.expect(!DisplayArrangementSupport.isQuiet(b, quietList: [a.key]), "an identity not on the list is not quiet")

        let main = DisplayArrangementSupport.ScreenInfo(id: a, bounds: CGRect(x: 0, y: 0, width: 1512, height: 982), isMirrored: false)
        let mirror = DisplayArrangementSupport.ScreenInfo(id: b, bounds: CGRect(x: 1512, y: 0, width: 1920, height: 1080), isMirrored: true)
        suite.expect(DisplayArrangementSupport.visibleTiles([main, mirror]) == [main], "a mirrored display has no tile of its own")

        let tiles = DisplayArrangementSupport.layout([main], fitting: CGSize(width: 300, height: 200), padding: 10)
        suite.expect(tiles.count == 1 && tiles[0].frame.width <= 300 && tiles[0].frame.height <= 200,
                     "a single screen's tile fits inside the box")

        suite.expect(DisplayArrangementSupport.shouldAutoOpen(acceptsUserInteraction: true, expanded: false, currentModule: nil),
                     "a closed island always accepts the auto-open")
        suite.expect(DisplayArrangementSupport.shouldAutoOpen(acceptsUserInteraction: true, expanded: true, currentModule: .displays),
                     "a second connection while displays is already open folds in")
        suite.expect(!DisplayArrangementSupport.shouldAutoOpen(acceptsUserInteraction: true, expanded: true, currentModule: .mixer),
                     "an island open on something unrelated is not interrupted")
        suite.expect(!DisplayArrangementSupport.shouldAutoOpen(acceptsUserInteraction: false, expanded: false, currentModule: nil),
                     "an island that cannot accept interaction never auto-opens")

        suite.expect(DisplayArrangementSupport.countdownAction(duration: 6, hovering: false, dragging: false) == .schedule(6),
                     "idle with auto-dismiss on schedules the full duration")
        suite.expect(DisplayArrangementSupport.countdownAction(duration: 6, hovering: true, dragging: false) == .cancel,
                     "hovering cancels the countdown")
        suite.expect(DisplayArrangementSupport.countdownAction(duration: 6, hovering: false, dragging: true) == .cancel,
                     "dragging cancels the countdown")
        suite.expect(DisplayArrangementSupport.countdownAction(duration: 0, hovering: false, dragging: false) == nil,
                     "a duration of 0 means auto-dismiss is off")
    }
}
```

Add to `Tests/MetricsTests.swift`'s suite list (alongside the existing `("display-restoration", { ... })` tuple):
```swift
("display-arrangement", { DisplayArrangementTests.run(suite) }),
```

- [ ] **Step 2: Run tests to verify they fail**

Run: `./build.sh --test --test-suite=display-arrangement`
Expected: FAIL / build error — `DisplayArrangementSupport` does not exist yet.

- [ ] **Step 3: Implement `DisplayArrangementSupport` in `Sources/Vorssaint/Services/Display/DisplayArrangementSupport.swift`**

`identity` builds `key` as `"\(vendor):\(model):\(serial)"` when `serial != 0`, else `"name:\(name)"`. `parseQuietList`/`encodeQuietList` split/join on `","`, same style as `NotchSupport.modules(in:)`'s `notchHiddenModules` parsing. `layout` translates all bounds so their union's origin is `(0, 0)`, scales uniformly by `min((box.width - 2*padding) / unionWidth, (box.height - 2*padding) / unionHeight)`, and offsets by `padding`. `countdownAction` returns `nil` when `duration <= 0`, else `.cancel` when `hovering || dragging`, else `.schedule(duration)`.

- [ ] **Step 4: Run tests to verify they pass**

Run: `./build.sh --test --test-suite=display-arrangement`
Expected: PASS, all `DisplayArrangementTests` checks OK.

- [ ] **Step 5: Commit**

```bash
git add Sources/Vorssaint/Services/Display/DisplayArrangementSupport.swift Tests/DisplayArrangementTests.swift Tests/MetricsTests.swift
git commit -m "feat: add pure display-arrangement identity, layout and countdown logic"
```

---

## Task 2: Feature flag plumbing

**Files:**
- Modify: `Sources/Vorssaint/Core/FeatureCatalog.swift`
- Modify: `Sources/Vorssaint/Core/Defaults.swift`
- Modify: `Sources/Vorssaint/App/FeatureRuntime.swift`
- Modify: `Sources/Vorssaint/Core/FeaturePresets.swift`
- Modify: `Sources/Vorssaint/UI/Settings/FeatureHubSettings.swift`
- Modify: `Sources/Vorssaint/UI/Settings/FeatureVisibilitySupport.swift`
- Modify: `Sources/Vorssaint/Services/Notch/NotchSupport.swift`

**Interfaces:**
- Consumes: nothing from Task 1.
- Produces (consumed by Tasks 3-5): `AppFeature.notchDisplayArrangement`; `NotchModule.displays`; `DefaultsKey.notchDisplayArrangementEnabled` (`Bool`, default `true`), `DefaultsKey.notchDisplayArrangementDismissDelay` (`Double` seconds, default `6`, `0` = off), `DefaultsKey.notchDisplayArrangementQuietList` (`String`, comma-joined keys, default `""`).

This task is wiring, not new behavior: follow `notchAccessories` as the template at every touch point found below. There is no new logic to unit test here; the codebase's existing exhaustiveness tests (`FeatureHubLayoutTests`, `SettingsSearchCoverageTests` — both already iterate every `AppFeature`/`NotchModule` case) are the safety net, and a missing `switch` case fails the Swift build outright.

- [ ] **Step 1: Add the feature and module cases**

In `FeatureCatalog.swift`, add `notchDisplayArrangement` to the "Dynamic Island" group line (next to `notchAccessories`), matching every switch in that file that already handles `.notchAccessories` (symbol — e.g. `"rectangle.on.rectangle"` — defaultsKeys `[DefaultsKey.notchDisplayArrangementEnabled, DefaultsKey.notchDisplayArrangementDismissDelay, DefaultsKey.notchDisplayArrangementQuietList]`, group `.dynamicIsland`). In `NotchSupport.swift`, add `case displays` to `NotchModule` with a symbol (e.g. `"rectangle.3.group"`), a free shortcut key, and `isAvailable(in:)` returning `AppFeature.notchDisplayArrangement.isAvailable(in: defaults)`; add a line to `modules(in:)`'s filter chain: `&& ($0 != .displays || defaults.bool(forKey: DefaultsKey.notchDisplayArrangementEnabled))`, mirroring the `.timer`/`.camera`/`.watch` lines already there.

- [ ] **Step 2: Add defaults keys and their defaults**

In `Defaults.swift`, declare the three keys next to `notchAccessoriesEnabled`, and add their default values (`true`, `6`, `""`) to the defaults-registration dictionary the same way `notchAccessoriesEnabled: true` is registered there.

- [ ] **Step 3: Wire FeaturePresets**

In `FeaturePresets.swift`, add `.notchDisplayArrangement` to the `case .notchAccessories: return .periodic` line (grouped together). (`FeatureRuntime.swift`'s entry is added in Task 3, alongside the service it references, so this task's build stays green on its own.)

- [ ] **Step 4: Wire Settings surfaces**

In `FeatureHubSettings.swift`, add the hub title/description strings dispatch for `.notchDisplayArrangement` next to `.notchAccessories`'s. In `FeatureVisibilitySupport.swift`, add it to the `.notch` group's case list (the `[.notch, .notchCalendar, ..., .notchAccessories, ...]` array) and give it a `FeatureSettingsDestination` (reuse the same destination `.notch` section other island extensions use, unless the exact settings page differs — builder's call).

- [ ] **Step 5: Build**

Run: `./build.sh --test`
Expected: full suite PASSES, including the pre-existing `FeatureHubLayoutTests`/`SettingsSearchCoverageTests` (proof this wiring is complete and exhaustive).

- [ ] **Step 6: Commit**

```bash
git add Sources/Vorssaint/Core/FeatureCatalog.swift Sources/Vorssaint/Core/Defaults.swift \
        Sources/Vorssaint/Core/FeaturePresets.swift \
        Sources/Vorssaint/UI/Settings/FeatureHubSettings.swift Sources/Vorssaint/UI/Settings/FeatureVisibilitySupport.swift \
        Sources/Vorssaint/Services/Notch/NotchSupport.swift
git commit -m "feat: register the display-arrangement feature and notch module"
```

---

## Task 3: NotchDisplayArrangementService

**Files:**
- Create: `Sources/Vorssaint/Services/Notch/NotchDisplayArrangementService.swift`

**Interfaces:**
- Consumes: everything from Task 1's `DisplayArrangementSupport`; `DefaultsKey.notchDisplayArrangement*` from Task 2; `NotchService.shared.open(_:pinned:takeFocus:)`, `.collapse()`, `.acceptsUserInteraction`, `.expanded`, `.selected` (all already `internal`, readable from this file).
- Produces (consumed by Task 4's view): `NotchDisplayArrangementService.shared`, an `ObservableObject` with:
  - `@Published private(set) var tiles: [DisplayArrangementSupport.ArrangementTile]`
  - `func name(for id: DisplayArrangementSupport.DisplayIdentity) -> String`
  - `func isQuiet(_ id: DisplayArrangementSupport.DisplayIdentity) -> Bool`
  - `func toggleQuiet(_ id: DisplayArrangementSupport.DisplayIdentity)`
  - `func pointerEntered()`, `func pointerExited()`
  - `func beginDrag(_ id: DisplayArrangementSupport.DisplayIdentity)`
  - `func updateDrag(_ id: DisplayArrangementSupport.DisplayIdentity, to point: CGPoint)`
  - `func endDrag(_ id: DisplayArrangementSupport.DisplayIdentity)`
  - `func start()`, `func stop()`, `func syncWithPreferences()`

- [ ] **Step 1: Implement identity snapshotting and the connect watcher**

Write `private func currentScreens() -> [DisplayArrangementSupport.ScreenInfo]` mapping `NSScreen.screens` to `(displayID via NSDeviceDescriptionKey("NSScreenNumber"), CGDisplayVendorNumber, CGDisplayModelNumber, CGDisplaySerialNumber, CGDisplayMirrorsDisplay != 0, frame)` — same `NSScreenNumber` lookup `BrightnessOSD.swift` already uses. `start()` registers an observer on `NSApplication.didChangeScreenParametersNotification` (same notification `BrightnessService.swift` observes) calling `screensChanged()`, then calls `screensChanged()` once immediately to seed `knownIdentities` without triggering an open. `stop()` removes the observer and cancels any pending dismiss work. `syncWithPreferences()` calls `start()` when `AppFeature.notchDisplayArrangement.isAvailable && UserDefaults.standard.bool(forKey: DefaultsKey.notchDisplayArrangementEnabled)`, else `stop()`.

- [ ] **Step 2: Implement `screensChanged()`**

```swift
private func screensChanged() {
    let screens = currentScreens()
    let visible = DisplayArrangementSupport.visibleTiles(screens)
    tiles = DisplayArrangementSupport.layout(visible, fitting: mapBoxSize, padding: 16)
    let current = Set(visible.map(\.id))
    let newOnes = DisplayArrangementSupport.newlyConnected(previous: knownIdentities, current: current)
    knownIdentities = current
    let quiet = DisplayArrangementSupport.parseQuietList(UserDefaults.standard.string(forKey: DefaultsKey.notchDisplayArrangementQuietList) ?? "")
    guard newOnes.contains(where: { !DisplayArrangementSupport.isQuiet($0, quietList: quiet) }) else { return }
    let service = NotchService.shared
    guard DisplayArrangementSupport.shouldAutoOpen(acceptsUserInteraction: service.acceptsUserInteraction,
                                                    expanded: service.expanded, currentModule: service.selected) else { return }
    service.open(.displays, pinned: true, takeFocus: false)
    rescheduleDismiss()
}
```
(`mapBoxSize` is a fixed constant sized for the island's expanded width — builder's call on the exact value, matching other modules' `pageSize` in `NotchView.swift`.)

- [ ] **Step 3: Implement the countdown, hover and drag hooks**

`pointerEntered()`/`beginDrag` set internal `hovering`/`dragging` flags and call `applyCountdown()`; `pointerExited()`/`endDrag` clear them and call `applyCountdown()`. `applyCountdown()` reads the stored dismiss-delay default and calls `DisplayArrangementSupport.countdownAction(duration:hovering:dragging:)`; on `.cancel`, cancel the pending `DispatchWorkItem`; on `.schedule(let delay)`, cancel then reschedule a `DispatchWorkItem { NotchService.shared.collapse() }` after `delay` on the main queue; on `nil` (auto-dismiss off), cancel and do nothing further. `rescheduleDismiss()` is `applyCountdown()` called with the current hover/drag state (used right after an open/fold-in).

- [ ] **Step 4: Implement `toggleQuiet` and the live drag-to-reposition**

`toggleQuiet(_:)` reads, flips membership of `id.key` in, and re-saves the quiet-list default via `DisplayArrangementSupport.parseQuietList`/`encodeQuietList`. `updateDrag(_:to:)` maps the dropped map-space point back to screen-space origin (inverse of the `layout` scale/translate used for `tiles`) and applies it with `CGBeginDisplayConfiguration` / `CGConfigureDisplayOrigin` / `CGCompleteDisplayConfiguration(_:.forSession)`, then calls `screensChanged()` to refresh `tiles` from the new live layout. Whether this applies on every drag frame or only in `endDrag` is left to the builder, per the spec.

- [ ] **Step 5: Wire FeatureRuntime and build**

In `FeatureRuntime.swift`, add a `.notchDisplayArrangement` entry mirroring `.notchAccessories`'s: `{ if AppFeature.notch.isAvailable { NotchService.shared.syncWithPreferences() } else { NotchDisplayArrangementService.shared.stop() } }`.

Run: `./build.sh --test`
Expected: full suite PASSES, including `display-arrangement` from Task 1.

- [ ] **Step 6: Commit**

```bash
git add Sources/Vorssaint/Services/Notch/NotchDisplayArrangementService.swift Sources/Vorssaint/App/FeatureRuntime.swift
git commit -m "feat: watch for new displays and drive the arrangement popup"
```

---

## Task 4: SwiftUI view and island wiring

**Files:**
- Create: `Sources/Vorssaint/UI/Notch/NotchDisplayArrangementView.swift`
- Create: `Sources/Vorssaint/Core/NotchDisplayArrangementStrings.swift`
- Modify: `Sources/Vorssaint/Core/FeatureStrings.swift` (add the dispatcher, next to `notchWatch`/`notchAccessories`'s)
- Modify: `Sources/Vorssaint/UI/Notch/NotchView.swift:583` (content switch), `:819` (title switch)

**Interfaces:**
- Consumes: `NotchDisplayArrangementService.shared` from Task 3.
- Produces: `NotchDisplayArrangementView(size: CGSize)`, matching the `NotchWatchView(size:)` / `NotchAgentsView(size:)` constructor shape already used by neighboring cases in `NotchView.swift`.

- [ ] **Step 1: Add the strings struct**

Create `NotchDisplayArrangementStrings` in `Core/NotchDisplayArrangementStrings.swift` following `NotchWatchStrings.swift`'s shape: a plain struct with the handful of fields this view needs (`title`, `quietListAdd`, `quietListRemove`, and an accessibility label for a tile), one `case` per `Language` in `Localization.swift` (18 total at the time of writing) — write clear English copy for `.enUS`; the spec doesn't pin wording for the others, so match the existing files' tone. Add the `notchDisplayArrangement(_ language:) -> NotchDisplayArrangementStrings` dispatcher to `FeatureStrings.swift`.

- [ ] **Step 2: Build the view**

`NotchDisplayArrangementView(size:)` renders `NotchDisplayArrangementService.shared.tiles` as proportionally-placed, labeled rectangles (label from `service.name(for:)`) inside a `ZStack`/`GeometryReader` sized to `size`. Each tile carries a `DragGesture(minimumDistance: 1)` whose `onChanged` calls `service.beginDrag(id)` (once) then `service.updateDrag(id, to:)`, and whose `onEnded` calls `service.endDrag(id)`. Each tile also shows a small control (e.g. a pin/mute icon button) calling `service.toggleQuiet(id)`, filled when `service.isQuiet(id)` is true. The whole view carries `.onHover { inside in inside ? service.pointerEntered() : service.pointerExited() }`.

- [ ] **Step 3: Wire into NotchView.swift**

Add `case .displays: NotchDisplayArrangementView(size: pageSize)` at line 583 (content switch) and `case .displays: return FeatureStrings.notchDisplayArrangement(language).title` at line 819 (title switch).

- [ ] **Step 4: Build**

Run: `./build.sh --test`
Expected: PASS — the two switches in `NotchView.swift` are exhaustive over `NotchModule`, so a missing case would have failed to build; a clean build here is the task's pass signal (there is no automated UI test harness in this codebase for SwiftUI view bodies, consistent with how the other notch module views — e.g. `NotchWatchView` — are verified).

- [ ] **Step 5: Manual check**

Launch the built app, connect (or simulate via System Settings > Displays if no physical second display is available) an external display, and confirm: the island opens on the arrangement map without stealing focus from the frontmost app, the tiles are labeled, dragging a tile repositions the real display, and the quiet-list toggle is reachable per tile.

- [ ] **Step 6: Commit**

```bash
git add Sources/Vorssaint/UI/Notch/NotchDisplayArrangementView.swift Sources/Vorssaint/Core/NotchDisplayArrangementStrings.swift \
        Sources/Vorssaint/Core/FeatureStrings.swift Sources/Vorssaint/UI/Notch/NotchView.swift
git commit -m "feat: add the display-arrangement map view to the island"
```

---

## Task 5: Settings — toggle, countdown duration, quiet-list management

**Files:**
- Modify: `Sources/Vorssaint/UI/Settings/NotchSettings.swift`

**Interfaces:**
- Consumes: `DefaultsKey.notchDisplayArrangement*` (Task 2), `NotchDisplayArrangementService.shared` (Task 3, for listing/removing quiet-listed entries by name where available).

- [ ] **Step 1: Add the feedback toggle**

In the same `SettingsCard` block that already lists `toggleCard` entries for `.notchAccessories` etc. (around line 636 per the existing `accessoriesAvailable`/`toggleCard` pattern), add one for display arrangement bound to `@AppStorage(DefaultsKey.notchDisplayArrangementEnabled)`, gated on `AppFeature.notchDisplayArrangement.isAvailable`, following the same `reason`/`reservesReason`/`unavailableAction` shape as the neighboring entries.

- [ ] **Step 2: Add the countdown duration control**

Add a `Picker` bound to `@AppStorage(DefaultsKey.notchDisplayArrangementDismissDelay)` with a small fixed set of options (e.g. 3s / 6s / 10s / 20s / Off, where Off stores `0`) — exact option set and placement in the page are left to the builder; there's no existing duration-with-off picker in this file to copy verbatim, but `Picker(music.preferredPlayer, selection: $preferredPlayer)` (line 454) shows the binding style already used.

- [ ] **Step 3: Add quiet-list management**

Add a small list showing each entry currently in `DefaultsKey.notchDisplayArrangementQuietList` (parsed via `DisplayArrangementSupport.parseQuietList`) with a remove control per row. Showing a friendly name instead of the raw identity key requires the display to be currently connected (via `NotchDisplayArrangementService.shared`); when it isn't, falling back to the raw key is acceptable — this is explicitly left open in the spec's "left to the builder" list.

- [ ] **Step 4: Build**

Run: `./build.sh --test`
Expected: PASS.

- [ ] **Step 5: Manual check**

Open Settings, confirm the toggle, duration picker, and quiet list render and persist (toggle off/on, change duration, add/remove a quiet-list entry via the popup and confirm it reflects here).

- [ ] **Step 6: Commit**

```bash
git add Sources/Vorssaint/UI/Settings/NotchSettings.swift
git commit -m "feat: add display-arrangement settings"
```
