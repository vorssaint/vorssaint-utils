InstantSpaceSwitcher core, with two changes.

Source: https://github.com/jurplel/InstantSpaceSwitcher
Revision: 2b883a995d1c81fbc6d75704372a6a0b546bb1ff
License: MIT (see LICENSE).

Only the C core (`Sources/ISS`) is vendored: `ISS.c`, `event_serialize.c`,
`event_serialize.h` and `include/ISS.h`. The app, its hotkeys and its settings
are not; Vorssaint drives the core from `InstantSpacesService`.

Changes from upstream, both in `ISS.c`:

- The speed setting reaches the Dock on macOS 27. Upstream sent a fixed 9999
  fling on the ended phase there, so every speed behaved like Instant
  (https://github.com/jurplel/InstantSpaceSwitcher/issues/120). Speeds of 2000
  and above keep the 9999 fling; slower speeds pass their own velocity.
- The event tap listens only to the gesture and Dock control events its
  callback handles. Upstream also listened to every key press and passed it on
  unread.
