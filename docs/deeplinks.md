# Deep links

Vorssaint answers `vorssaint://` links, so Shortcuts, scripts and other apps can
open one of its surfaces without hunting for the menu bar icon.

```
open "vorssaint://command-bar"
open "vorssaint://command-bar?q=hello%20world"
open "vorssaint://feature/clipboardHistory"
open "vorssaint://clipboard"
open "vorssaint://screenshot"
open "vorssaint://scratchpad"
open "vorssaint://camera"
open "vorssaint://keep-awake/toggle"
open "vorssaint://color-picker"
open "vorssaint://ocr"
```

## Routes

| Link | Opens |
| --- | --- |
| `vorssaint://command-bar` | The Command Bar |
| `vorssaint://command-bar?q=<text>` | The Command Bar with the field filled. `q` is percent-encoded; `+` stays a `+`; an empty `q` opens the bare bar |
| `vorssaint://feature/<AppFeature raw value>` | The feature's own Settings page (or its section), e.g. `feature/clipboardHistory`, `feature/commandBar` |
| `vorssaint://clipboard` | Clipboard history |
| `vorssaint://screenshot` | Screenshot selection |
| `vorssaint://scratchpad` | Scratchpad |
| `vorssaint://camera` | Camera preview |
| `vorssaint://keep-awake/toggle` | Keep Awake on or off |
| `vorssaint://color-picker` | Color picker |
| `vorssaint://ocr` | Copy text from the screen |

Repeating a link does not close what it opened: panels come forward, and the
bar keeps what is typed in it. Tools that are actions rather than surfaces keep
their own meaning: `keep-awake/toggle` flips the state, and screenshot, OCR and
color picker start a new selection.

## What a link never does

- A link for a feature switched off in the Features hub does nothing.
- A link that needs Screen Recording, Camera or another permission does
  nothing when it is not granted. Deep links never cause a system prompt.
- A link naming an unknown route or feature is ignored.
- There is no route that opens a file, runs a script or passes a URL on.

## Notes

- The app is an accessory (`LSUIElement`): links are handled through
  `application(_:open:)`, the same path Finder New File uses, and a link that
  arrives at a cold start waits until the app is ready. A link that started
  the launch suppresses the onboarding and What's New windows for that launch.
- A `command-bar?q=` link that arrives while the bar shows a card or a category
  leaves it first, the way Esc does, and searches the whole bar; a bare
  `command-bar` link only brings the open bar forward.
- The Developer build registers `vorssaint-dev://` instead, so it can be
  installed next to the release app without one answering for the other.
- URLs longer than 2048 bytes and `q` values longer than 512 bytes are
  refused.
