# Permissions

Vorssaint asks for a macOS permission only when a feature actually needs it, and every one of them is optional. Skip a permission and the feature that leans on it simply stays off or runs in a lighter mode, while the rest of the app carries on as normal. The first run walks you through each grant, and you can come back to it anytime from Settings under About.

You can review or change every grant in System Settings, under Privacy and Security, and reset them whenever you like. The [troubleshooting guide](TROUBLESHOOTING.md) shows how.

| Permission | Optional | Powers |
|---|---|---|
| System & App Protection Override | Yes | Scroll direction, Window Layout, the app and window switcher, Dock Preview, Dock click to minimize, middle click, paste as plain text, Finder cut and paste, quit on close, radial menu key actions, optional notch notification mirroring and keyboard feedback |
| Screen Recording | Yes | Window previews, screenshots, copy text from screen, magnified color picking, screen recordings and Mac sound in audio-only recordings |
| System Audio Recording | Yes | Volume Mixer, optional live equalizer and Mac sound in audio-only and screen recordings |
| Microphone | Yes | Microphone audio in audio-only and screen recordings, only when you turn it on |
| Camera | Yes | The camera preview mirror, floating or inside the notch |
| Calendars | Yes | Upcoming appointments in the notch |
| Bluetooth | Yes | Accessory battery levels in Monitor, optional accessory alerts in the notch and Bluetooth on sleep |
| Files and Folders | Yes | Monitoring downloads in a folder you choose |
| Notifications | Yes | Keep awake, battery, Monitor and update alerts |
| Full Disk Access | Yes | A deeper uninstaller scan and the optional cleanup offer for apps moved to the Trash |
| Administrator (one time) | Yes | Password free closed lid toggling |
| Automation | Yes | Finder actions and supported music playback controls |
| App Management | Yes | App installs, updates and removal |

## Privacy

Vorssaint is local-first: there is no account, no analytics and no automatic telemetry. Access granted through these permissions is used only for the features described in this guide. Captured content leaves the Mac only when you explicitly share it, such as from the Share menu or with a temporary link. macOS shows broad warnings for permissions such as System & App Protection Override because they let features control other apps, simulate shortcuts and read window information. The [privacy guide](PRIVACY.md) lists everything the app reads and every connection it opens.

## System & App Protection Override

**Why it comes up.** macOS keeps control of keyboard and pointer input, along with the ability to read other apps' windows, behind the **System & App Protection Override** permission (listed as **Device Control & Data Access** on macOS 27.0–27.2, and **Accessibility** on macOS 26 and earlier).

**What uses it.**

- **Notch**, for optional mirroring of new visible notifications, opening their original native action and optionally hiding the original banner, plus system key feedback. Scrolling gestures inside the notch window need no global input permission.
- **Scroll direction inverter**, which flips the mouse wheel.
- **Window Layout**, which moves or resizes windows when you use a layout action, shortcut or optional trackpad or mouse gesture.
- **App and window switcher**, which captures the switcher hotkey and reads the window list.
- **Dock Preview**, which reads Dock items and brings windows forward for a temporary peek.
- **Dock click to minimize**, which spots clicks on the Dock icon of the active app and minimizes or restores its windows.
- **Middle click**, which turns a three finger press on the trackpad into a middle click.
- **Paste as plain text**, which presses ⌘V for you after stripping the formatting.
- **Finder cut and paste**, which steps in on ⌘X and ⌘V while Finder is in front.
- **Quit on close**, which spots when an app's last window goes away.
- **Radial menu**, for wheel actions that press a key combo or a media key
  for you and for the optional side button trigger; opening apps, files and
  links with the keyboard shortcut alone needs nothing.

**If you say no.** These features stay off. Once macOS reports the grant, Vorssaint brings them to life with no relaunch.

**Optional.** Yes. How you grant it depends on your macOS version:

* **macOS 27.2 and earlier:** macOS shows a system prompt the first time a feature needs it. You can also grant it later in **System Settings → Privacy & Security**, under **Device Control & Data Access** on macOS 27.0–27.2 or **Accessibility** on macOS 26 and earlier.
* **macOS 27.3 and later:** macOS no longer shows the legacy prompt. Requesting access registers Vorssaint under **Recently Requested** in **System Settings → Privacy & Security → System & App Protection Override**. Open that pane, click **`+`**, choose **Vorssaint** under **Recently Requested** (or **`+` → Choose App… → Vorssaint** if it is not listed), then click **Override System Protections**. macOS will warn that Vorssaint can control other apps and settings and read your data; read the warning and decide whether to continue. Vorssaint needs this access to work with **Dock** and **Finder**. macOS also lets you choose only the apps it may control instead.

## Screen Recording

**Why it comes up.** On macOS, reading other windows' titles and grabbing their thumbnails counts as screen recording.

**What uses it.** The window switcher and Dock Preview for live thumbnails and titles, screenshots and copy text from screen for the area you select, and the screen recorder for the area, window or display you choose.

Recording Mac sound uses the macOS screen capture service even in audio-only mode. In that mode, Vorssaint saves no video. Recording just the microphone skips screen capture and input tracking.

The color picker also uses this permission for Vorssaint's magnifier and keyboard controls. Arrow keys select a pixel; Return or keypad Enter copies its color and closes the picker. C copies without closing. Without this permission, the native macOS color picker remains available.

**If you say no.** The switcher falls back to app icons. Dock Preview, screenshots, copy text from screen and screen recording stay unavailable. With Microphone access, you can still record just the microphone. Select **Record the microphone**, turn off **Record the sound of the Mac** and click **Record audio**.

**Optional.** Yes. Previews and text recognition stay on your Mac. You can share a screenshot through the macOS Share menu or create a temporary link. In the video editor, creating a temporary link uploads the finished video with the audio tracks you keep.

## System Audio Recording

**Why it comes up.** macOS asks for permission to capture sound directly from apps.

**What uses it.** The Volume Mixer, the optional live equalizer in Dynamic Island and the recorder when you select Mac sound. In Screen recording settings, choose Mac sound, the microphone or both, then click **Record audio** to record without video.

If you select both sources for an audio-only recording and only one provides audio data, Vorssaint saves the available audio and warns you. If neither provides data, the recording fails.

**If you say no.** Apps keep using normal system audio. The mixer cannot adjust or route individual apps, and the island uses animated music bars. The recorder can use sound from the screen capture stream when available. Recording just the microphone needs no system audio access.

**Optional.** Yes. The mixer and equalizer process audio in memory. If you route an app to AirPlay, macOS streams its sound to the speaker you choose on your local network.

## Microphone

**Why it comes up.** macOS asks before an app can record your microphone.

**What uses it.** The recorder uses the microphone only when you turn it on for an audio-only or screen recording. In the video editor, you can adjust or remove the microphone track separately.

**If you say no.** You can still record the screen without the microphone. To record just Mac sound, select **Record the sound of the Mac**, turn off **Record the microphone** and click **Record audio**.

**Optional.** Yes. Vorssaint saves audio-only recordings to a file without opening the video editor or uploading the recording. You can share the saved file yourself. Temporary recording links are available only for videos.

## Camera

**Why it comes up.** macOS asks before any app can show the camera image.

**What uses it.** Camera preview, either in its floating mirror or inside the notch. The camera starts only from an explicit action and stops when the preview closes, its notch section is hidden, the feature is disabled or the Mac locks.

**If you say no.** The preview window explains the state and offers the System Settings shortcut. Everything else in the app carries on as normal.

**Optional.** Yes. The image goes straight to the local preview. This feature does not save or upload camera frames. Visible notch content can still appear in a screenshot or recording when you include the notch in captures.

## Calendars

The optional notch calendar asks for access when you press its permission button. macOS calls this full calendar access; Vorssaint uses it only to read appointments and never modifies them. If access is denied, the calendar shows a System Settings shortcut while the rest of the notch remains available. Event content stays on this Mac.

## Bluetooth

**Why it comes up.** macOS asks before an app can use Bluetooth. Some accessories report their battery level only when an app talks to them over Bluetooth, and recent macOS versions also ask before an app checks or switches Bluetooth itself.

**What uses it.**

- **Monitor**, for the battery level of keyboards, mice, headphones and other accessories. It is read only while the battery details are open or while you show it in the menu bar or in the Power card. Both stay off until you turn them on.
- **Notch**, for the optional accessory alerts when an accessory connects or runs low.
- **Bluetooth on sleep**, which checks and switches Bluetooth around sleep while you have it turned on.

**If you say no.** Accessories that report their battery to macOS directly, as many keyboards, mice and trackpads do, still show it. Others can be missing from the list and from accessory alerts. Bluetooth on sleep may be unable to switch Bluetooth off and back on.

**Optional.** Yes. Battery levels and the Bluetooth state are read on your Mac and never leave it.

## Files and Folders

Download monitoring watches only the folder you choose in the system picker. Folder access is stored as a local bookmark and does not travel in a settings backup. If the folder becomes unavailable or access is revoked, the notch asks you to choose it again. It does not scan other folders or need Full Disk Access for this feature.

## Notifications

**Why it comes up.** So the app can post the odd alert when something you set up actually happens.

**What uses it.**

- **Keep awake**, with a note when a keep awake timer finishes.
- **Battery**, with the battery protection alerts.
- **Monitor**, with optional alerts for the conditions you turn on.
- **Updates**, with a one time note when a new version shows up, and only while automatic update checks are on.
- **App updates**, with a note when other apps on the Mac have a newer version, and only while the background check is on.

**If you say no.** These system notifications are not posted. Status remains available inside the app, and alarms from timers you start still work. Mirroring existing system banners uses System & App Protection Override instead of this permission.

**Optional.** Yes.

## Full Disk Access

**Why it comes up.** The uninstaller hunts down the files an app leaves behind, like caches, preferences and logs. Some of those spots are protected by macOS and only open up with Full Disk Access.

**What uses it.** The uninstaller, for a deeper scan. The optional Finder cleanup offer watches for an app moving from an Applications folder into your local Trash. You choose the data to remove and confirm that you intended to uninstall the app. Cancel if an updater moved it.

**If you say no.** The uninstaller still works and scans the places it can reach. It just might not surface files tucked away in protected folders, and the cleanup offer for trashed apps stays off.

**Optional.** Yes. There is no pop up for Full Disk Access. On macOS 27.2 and earlier, add Vorssaint in **System Settings → Privacy & Security → Full Disk Access**; Vorssaint opens that pane for you when the feature calls for it. On macOS 27.3 and later, the same manual add-and-override flow as System & App Protection Override applies: open **Full Disk Access**, click **`+`**, choose **Vorssaint** (under **Recently Requested** or **Choose App…**), click **Override System Protections**, and read the macOS warning before deciding whether to continue.

## Administrator, one time and optional

**Why it comes up.** Keeping the Mac awake with the lid shut relies on `pmset disablesleep`, which needs administrator rights. So it does not have to ask for your password every time you flip closed lid mode, Vorssaint can install a tightly scoped `sudoers` rule that allows only that single command.

**What uses it.** Closed lid keep awake.

**If you say no.** Closed lid mode still works. macOS just asks for your administrator password each time you turn it on or off.

**Optional.** Yes, and it is a one time choice. The rule is limited to `pmset disablesleep` and nothing else, and it goes away on its own when you uninstall Vorssaint or reset things from Settings under Advanced.

## Automation

**Why it comes up.** A few features ask another app to carry out an action you choose. macOS protects that interaction with permission for each target app.

**What uses it.**

- **Finder cut and paste**, which reads the current Finder selection and the destination folder, then moves the files.
- **Uninstaller**, which moves leftover files to the Trash.
- **Empty the Trash** in Quick toggles, which asks Finder to empty it. The other quick toggles, dark mode included, need no permission.
- **Dynamic Island playback**, when a music app requires Automation to control its own playback while another app is active. Only playback commands declared by the selected app are used; an explicit button requests permission before a new action can be sent. The shuffle button on the music page reads and switches only the shuffle setting the app declares, and reads whether shuffle is available for what is playing when the app declares that too. Until the app is allowed, its first press only asks for this permission, even for an app whose playback controls work without it.

**If you say no.** Those Finder steps will not go through. Music stays visible, and you can open its player to control it there. You can switch Automation back on in System Settings, under Privacy and Security, Automation.

**Optional.** Yes.

## App Management

**Why it comes up.** macOS protects installed app bundles from changes by apps signed by another developer.

**What uses it.** The package manager, App updates and disk image installer, when they install, replace or remove apps.

**If you say no.** Package updates keep working, but operations that change installed apps can be blocked. You can grant access later in System Settings, under Privacy and Security, App Management.

**Optional.** Yes. macOS records the request when an update first tries to change an installed app, so Vorssaint cannot check the status beforehand.

## Resetting permissions

To clear what you have granted and start over, follow the reset steps in the [troubleshooting guide](TROUBLESHOOTING.md#resetting-permissions), or use Settings under Advanced, which clears every permission, the login item and the closed lid rule while leaving the app in place.
