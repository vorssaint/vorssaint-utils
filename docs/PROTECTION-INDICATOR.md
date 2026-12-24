# System & App Protection Override indicator

On macOS 27.3 and later, if you grant Vorssaint Accessibility access, which macOS calls System & App Protection Override, macOS draws a security indicator so you always know an app runs with that access. The indicator is owned by macOS, not by Vorssaint. This page explains what it is and what the General settings option for it does.

## What the indicator is

The indicator is macOS's own security UI. It has two surfaces:

- A Live Activity that macOS shows while Vorssaint, or any other app with scoped access, runs with the override.
- A fallback menu-bar icon that macOS shows when the Live Activity is not available.

It is not Vorssaint's own menu-bar icon. Vorssaint's icon is separate and is managed from Dynamic Island settings.

## What the option does

A General settings option, off by default, hides the indicator. It appears only on macOS 27.3 and later while Vorssaint has Accessibility access.

When you turn it on, Vorssaint hides both surfaces and keeps your permission exactly as it was:

- The Live Activity is suppressed for Vorssaint through the accessibility system's per-client opt-out.
- The fallback menu-bar status item's visibility preference is cleared.

Vorssaint records the state of both surfaces before it changes anything, writes that record before the first change, and puts the state back if you turn the option off, quit, or uninstall. If macOS refuses the change, the option says so and offers a button that opens the System & App Protection Override pane in System Settings.

## What it does not do

The option does not:

- Change the Accessibility permission. Your grant stays exactly as you set it and remains active.
- Hide the indicator for other apps. Only Vorssaint's own Live Activity and the shared fallback icon are touched.
- Touch Vorssaint's own menu-bar icon, which is hidden separately in Dynamic Island settings.

## Turning it off

Turning the option off restores the captured state and shows the indicator again. Nothing else changes. The option is fully reversible, and the revert record is kept beside Vorssaint's own settings so it is removed on uninstall.

## Privacy and safety

- Everything happens on your Mac. Nothing leaves it.
- The only preferences written are the two macOS owns for the indicator itself, and both are restored on disable.
- The Accessibility permission is never modified.

For more about Vorssaint's other permissions, see the [permissions guide](PERMISSIONS.md).
