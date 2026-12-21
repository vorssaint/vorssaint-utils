# Follow agent sessions in the notch

In **Dynamic Island → Content → AI Agents**, select the providers you use and turn on
**Monitor agent sessions**. The **Sessions** tab shows each conversation. Its card
lights up when the agent needs input or finishes a turn. When a turn finishes,
the closed island also shows its card for five seconds. Click it there or in
**Sessions** to open the originating chat, terminal tab or pane. The × button
hides the banner and leaves the card highlighted in **Sessions**. If the
integration cannot identify a destination, you can acknowledge the alert on the card.

Under **Sessions**, use **Hide finished tasks after** to choose how long a card
stays visible after a task finishes. The default is **24 hours**. Choose **Never**
to keep finished cards visible while their sessions remain open. Increasing the
delay restores hidden cards silently. New work and questions always bring the card
back. Hiding a card leaves the conversation and usage history intact.

## Connect an agent

- **Claude Code** discovers interactive sessions in the selected Claude profile.
  To receive hook events from the default profile, choose **Install integration**
  and restart Claude Code. When Claude reports background tasks or scheduled
  wakeups, the card stays active until the parent finishes with no work pending.
  In the **Code** tab of Claude Desktop, questions highlight the card silently.
  Only the final response plays the completion sound.
- **Claude Desktop · Chat** uses Accessibility to follow the displayed chat. Enable
  this option and grant Accessibility to the copy of Vorssaint you use. When
  Claude stays completely hidden, a completion alert can arrive late.
- **Codex Desktop** shows chats from local turn records. For **Codex CLI** input
  alerts, install the integration and trust its entries in Codex under `/hooks`.

You can remove an integration installed for another provider from the Sessions card.

macOS asks for Automation access the first time you open a card for Terminal.app
or iTerm2. To change a previous decision, use **Open Settings** on the card.
Reopening a hidden floating iTerm2 pane can require iTerm2’s Python API.

Under **Agent sounds**, input requests and completed tasks each have their own
sound, volume and mute switch. Imported WAV, MP3, AIFF and M4A files can be up
to 10 MB and 30 seconds.

## Add a terminal provider

Register the provider in `AgentProvider`. Verify its destinations before offering
the installer in **AI Agents**.
See the [OpenCode plugin](../Resources/opencode-vorssaint.mjs) for an example
of reporting lifecycle events. Send a stable native `session_id` and a
[session state](../Sources/Vorssaint/Services/AgentInteraction/AgentSessionEventDecoder.swift).
Use `completed` when a turn ends and `ended` when the session closes.

Identify the interactive client by its controlling terminal or native iTerm2
session. For a shared server, resolve which client owns the conversation before
reporting a terminal destination. The [session service](../Sources/Vorssaint/Services/AgentInteraction/AgentInteractionService.swift)
handles window selection and acknowledges the alert after opening the destination.
Test a new integration alongside another agent in the same project, switching
both ways between tabs in Terminal.app and between tabs and panes in iTerm2.
