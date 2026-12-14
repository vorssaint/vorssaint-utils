# Recording projects

1. In the recording editor, press **⌘S** or choose **Save Project** from the folder menu. Give the project a unique name. After the first save, edits save automatically. The folder icon shows progress or a warning if a save fails. Wait for the save to finish before moving the folder.
2. Choose **Projects** in the Dynamic Island section grid or press **⌥⌘J** while the island has keyboard focus. You can also press **⌘O** in the editor or choose **Open Project** in Screen Recording settings. Pick a thumbnail to continue editing. Opening the same project again brings its editor forward. Undo and redo belong to the current editing session.
3. Use **Export** or **⌘E** to render the selected format. Select Video for MP4. **⇧⌘S** lets you choose the export destination. Closing an editor without a saved project offers to save one, even after export. Choosing **Close without saving** keeps your exports and discards the editable take.

## Monitor a recording

The floating controls show a separate peak meter for each enabled audio source. The speaker is Mac sound and the microphone is your voice input. Green bars show samples accepted by the writer. A red bar indicates a peak at or above full scale. An orange icon means five seconds of digital silence. A red icon means no buffers reached the writer for two seconds. Pause clears the readings. Before an important call, play a sound and speak to check both meters, then review a short test export.

## Recover work

After an unexpected exit, open **Projects**. Recovered recordings appear first. Open a draft and press **⌘S** to keep it as a new project. Unsaved edits use the last readable local edit file. A capture in progress can only recover completed movie fragments. The beginning may be unavailable after an early interruption, and the last few seconds may be missing. Damaged drafts remain visible so you can locate their files in Finder.

To revisit an earlier edit, choose the **Versions** clock beside a saved project and select a timestamp. The newest previous edit comes first. Each version opens as an independent draft. Use **⌘S** and a new name to keep it. The project retains up to 30 previous changed saves, including automatic saves, sharing the original media. History starts with the first change saved in this version of the app.

## Change the sound

In the editor's folder menu, choose **Mac sound** or **Microphone**, then **Replace audio**. For new narration choose **Microphone → Record voiceover**. Start recording and speak while the muted original plays. Stop to apply the recording, or cancel to keep your existing audio. Select **Original** in the same submenu to restore the captured track.

A replacement starts at the beginning of the source recording and replaces the entire selected track. If it ends early the remainder is silent. Trims, cuts and export speed affect picture and sound together. The original media stays intact.

## Back up a project

Each folder in `~/Movies/Vorssaint Projects` is self-contained. Close the editor, then copy the entire folder. To restore a backup, place its folder directly inside the same library on a Mac with project support. Rename the folder in Finder while the editor is closed to change the name shown in the project browser.

The folder button on each row reveals the project in Finder. If the manifest or original movie is missing or damaged, restore a complete backup before resuming work.

**Keep projects private.** They include the original pixels and audio, including material hidden in the final export. See [project privacy](PRIVACY.md).
