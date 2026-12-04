# Keyboard Layers

Keyboard Layers gives any Mac keyboard the layers a programmable keyboard keeps in its firmware. Hold a layer key and the rest of the keyboard takes on that layer's keys. For example, hold Caps Lock and J becomes Left Arrow. Let go and every key is itself again.

It is built for people who use layers on a QMK, VIA or Keychron keyboard at their desk and miss them on the MacBook keyboard. You can import a layer straight from those keyboards' configurators.

## Turning it on

1. Install it from Settings → Features → Keyboard Layers.
2. Open Settings → Keyboard Layers and turn on **Enable keyboard layers**.
3. Grant Accessibility when macOS asks. Layers need it to see and change key presses.

A new setup starts with one layer, **Navigation**, held on Caps Lock on the built-in keyboard and filled with the **Arrows on IJKL** preset (see [Presets](#presets)), so Caps Lock + J is Left Arrow straight away. Every other key on that layer is blank, so a stray key does nothing while Caps Lock is held; **Restore normal keys** makes them type normally again.

## The editor

The page draws your Mac's own keyboard (US, European or Japanese layout) with the selected layer's keys on it, one tab per layer. Keys show what they type in your current input source, so a French or Dvorak keyboard shows its own letters. Switching input sources changes the labels, never the layer: layers belong to physical keys.

| On the drawing    | Meaning                                                      |
| ----------------- | ------------------------------------------------------------ |
| ▽ over the legend | **Normal**: the key types what it always types (the default) |
| Empty key         | **Blank**: the key does nothing while the layer is on        |
| Coloured legend   | **Assigned**: the key sends what is shown                    |
| Filled key        | The layer key itself                                         |

Hover over a key to see straight away what it sends, for example "S → Home". Click a key to change it. Press the key or shortcut it should send, or pick one from the list of keys a laptop doesn't have, such as Home, End and the page keys. You can add modifiers, and set the key back to **Normal** or **Blank**.

Below the drawing:

- **Blank unset keys** makes every normal key blank. Many firmware layers are set up this way. Modifiers stay normal.
- **Restore normal keys** turns every blank key back into a normal key and leaves assigned keys alone.
- **Clear layer** sets every key on the layer back to normal, after asking.

The top row (brightness, media and F1–F12) isn't part of layers.

## Layer keys and modes

Each layer has its own settings:

- **Layer key.** Caps Lock, any left or right modifier, Escape, Insert, Home, End, Page Up, Page Down, Forward Delete, Keypad Clear, and on European and Japanese keyboards §, 英数 and かな. These keys type nothing on their own, so holding one never delays typing. A modifier used as a layer key only switches its layer and no longer works in shortcuts: with Left Control as a layer key, Left Control + C doesn't copy, so use Right Control for shortcuts. The page warns about this for left-side modifiers, which most shortcuts use.
- **Turns on.** Choose **While held** (the default), **While held; double-tap to lock**, or **Tap to toggle**.
- **Keyboards.** Choose **Built-in keyboard** (the default), **All keyboards** or **External keyboards**. Keep a keyboard whose firmware already has layers out of scope, so its layers are not applied twice.
- **Tapped on its own.** What a quick tap of the layer key sends: nothing (the default), Escape, Return, Tab, Delete or Space. With Caps Lock as the layer key, Shift + Caps Lock still turns real Caps Lock on and off. Hidden for **Tap to toggle**, where every tap toggles the layer.
- **Use the layer key as a Super key too.** Pick modifiers, drawn the same way as on the Super key page. While the layer is on, every key it doesn't assign (normal and blank keys) also sends them. With ⌃⌥⌘ picked, J is still Left Arrow but Caps Lock + 4 sends ⌃⌥⌘4. Pick none to turn this off.

## Exceptions

Add apps to the **Exceptions** list at the bottom of the page (shown while layers are on) so their keys arrive untouched. Each app has its own setting for when layers pause:

| Setting                      | Layers pause                                        | Use it for                                                                                                                                                                         |
| ---------------------------- | --------------------------------------------------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| **While in front** (default) | Only while you're using that app                    | Remote desktop and virtual machine apps (Windows App, Screen Sharing, Jump Desktop, Parallels, VMware Fusion, UTM), and games that bind Caps Lock or the right-hand modifiers      |
| **While open**               | The whole time the app runs, even in the background | Keyboard-sharing apps (Deskflow, Barrier, Input Leap, Synergy). They send your keys to another computer while some other Mac app is in front, so "in front" would never catch them |

While layers are paused, Caps Lock and the other layer keys are their normal selves. Switching to or from a "While in front" app takes a fraction of a second. A layer key held across that switch is let go. The page shows when layers are paused and why. Hover over an app's setting for a reminder of what it does.

## Sharing a key with the Super key

The Super key and a layer both default to Caps Lock. If the Super key is on and uses a layer's key, the Super key keeps it and the layer's settings show two buttons:

- **Use it for this layer** turns the Super key off and gives the key to the layer.
- **Use it for both** does the same, then picks the Super key's modifiers under **Use the layer key as a Super key too**. Keys you assigned send their layer output, and every other key gets the Super key's modifiers.

## Locked layers

A layer set to **While held; double-tap to lock** or **Tap to toggle** can stay on without its key held. While it does, a small pill with the layer's name and a lock shows at the bottom of the screen.

You can also lock or unlock any layer from the menu bar. Right-click the Vorssaint icon and use the **Keyboard Layers** submenu. A tick marks a locked layer.

## Shortcuts still work

- Modifiers held with the layer key carry through. With J set to Left Arrow, layer key + Shift + J selects leftwards and layer key + ⌘ + J jumps to the start of the line.
- A key can send a full shortcut, such as ⌘⌥←. Modifiers you hold are added to it, unless you turn on **Ignore modifiers held while pressing it**.
- With the layer key up, nothing changes: ⌘J is still ⌘J.

## Importing a layer

Click **Import…** and choose an export from one of these:

- **Keychron Launcher.** Use Export on the keymap page.
- **VIA.** Use Save + Load, then Save.
- **Vial.** Save a `.vil` file.
- **QMK Configurator.** Export the `keymap.json`.

Pick the layer to import. Vorssaint works out which physical key each position is from the export's own base layer, so no keyboard definition files are needed. Function keys, media keys, lighting keys and macros are skipped, and the sheet tells you how many. Choose whether keys left empty on the keyboard stay blank or become normal keys. Pick its **Layer key** in the sheet: it starts on the first free one. If Caps Lock, the usual firmware layer key, is already taken by another layer, the sheet says which.

## Presets

**Presets** adds a ready-made layer on the next free layer key:

- **Arrows on IJKL, with Home, End and page keys**: I J K L are the arrows, U and O (and S and F, for the left hand) are Home and End, E and D are Page Up and Page Down, and H and N are the two deletes.
- **Arrows on HJKL (Vim)**.

## Limits

- **Secure Input.** While a password field, Terminal's Secure Keyboard Entry or another app has Secure Input on, macOS hides keystrokes from Vorssaint and layers pause. The page says which app is holding it.
- **The Super key.** The Super key and a layer can't both be on for one key; see [Sharing a key with the Super key](#sharing-a-key-with-the-super-key). While the Super key is on, layer keys apply to every keyboard.
- **Other key remappers.** Karabiner-Elements or `hidutil` mappings of your own can clash. A layer key that something else already maps is refused, and the page says so.
- **Layer keys are spare function keys under the hood.** Vorssaint turns each layer key into F20, F19, F17 and so on, and takes them out again when the feature is turned off, the app quits or the app crashes. A keyboard with physical F13–F20 keys can trigger a layer from those keys.

## Troubleshooting

To see the keyboard mapping Vorssaint has in place, run:

```bash
hidutil property --matching '{"DeviceUsagePage":1,"DeviceUsage":6}' --get UserKeyMapping
```

That match reaches every service that can send keys, including the second interface QMK keyboards such as the Keychron Q11 send most keys through, which `--matching keyboard` misses. While layers are on, each layer key shows as an entry with a destination of `30064771183` (F20) or another spare function key. When the feature is off or the app has quit, those entries are gone. If one stays behind, turning Keyboard Layers on and off again removes it.

To see what the feature logged in the last few minutes, run:

```bash
log show --last 5m --predicate 'category == "KeyLayers"' --style compact
```

See also [Permissions](PERMISSIONS.md) and [Troubleshooting](TROUBLESHOOTING.md).
