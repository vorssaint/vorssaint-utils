# Deep links

Vorssaint registers the `vorssaint://` URL scheme. A link names one Command Bar row by its stable ID, and Vorssaint runs it the same way it runs that row's own shortcut. Shortcuts, scripts and launchers that can open a URL or run `open` can reach any installed tool this way.

Any local app can send these links. Links need the Command Bar installed in the features hub, but its window can stay closed and its shortcut can be off. With the Command Bar uninstalled, every link beeps and runs nothing.

```sh
open 'vorssaint://run/<id>'
open 'vorssaint://run/<id>?v=<number>'
```

- The scheme and `run` are case insensitive; the ID is case sensitive.
- `v` is an integer for rows that take one, clamped to the row's range.
- A row that confirms, or needs a number and gets no `v`, opens the Command Bar to ask.
- If the Command Bar is open when a link arrives, it closes before the row runs, so what was typed in it is not learned.
- A row whose setup is missing opens its Settings page.
- An unknown ID, or a row whose feature is uninstalled, beeps and runs nothing.
- A link that launches Vorssaint runs its row once the app has started.
- An app or System Settings row works before the Command Bar has opened. An app link waits for the app scan. A System Settings link opens the Command Bar, which runs the row once the panes load.
- A saved script runs from a link only when its entry in Settings has **Run from vorssaint:// links without opening the bar** on. This mark is separate from the global-shortcut mark, because any app can send a link. Without it, a link to the script beeps and runs nothing.

A link that runs nothing logs why. The Developer build answers `vorssaint-dev://` instead, so it never takes a link meant for the official app, and logs under `com.vorssaint.utils.dev`.

```sh
/usr/bin/log stream --predicate 'subsystem == "com.vorssaint.utils" AND category == "deeplink"'
```

## IDs

IDs are the stable `id` values in `Sources/Vorssaint/Services/CommandBar/CommandBarCatalog.swift`. The fixed families are:

| Family | Example |
| --- | --- |
| `action.<tool>` | `action.colorPicker`, `action.darkMode`, `action.emptyTrash` |
| `action.<tool>` with `v` | `action.volume?v=40`, `action.brightness?v=70` |
| `action.layout.<direction>` | `action.layout.leftHalf`, `action.layout.maximize` |
| `action.power.<action>` | `action.power.sleep` |
| `action.keepAwake.<minutes>` | `action.keepAwake.60` |
| `toggle.<feature>` | `toggle.scrollInverter.vertical` |
| `app.bundle.<bundle id>` | `app.bundle.com.apple.Safari` |
| `macsettings.<pane bundle id>` | `macsettings.com.apple.Displays-Settings.extension` |

Rows named after your own content, such as snippets, windows and clipboard items, have no fixed ID.
