# Follow agent sessions in the notch

Open **AI Agents → Sessions** to see which sessions are working, waiting for you,
or finished. Each session that needs attention shows a bell and a soft light in
the agent’s color that travels around its card. With Reduce Motion enabled, the
glow stays steady. Click the card to open the conversation or terminal
and continue there. Questions and approval dialogs are handled in the agent.
The **Usage** tab still shows limits, tokens and cost estimates.

## Set up session monitoring

1. Enable **Dynamic Island** and **AI Agents**, then select the agents you use.
2. Turn on **Monitor agent sessions**. Local Codex Desktop turns appear as they
   run. To receive hook events, click **Install integration** beside the agent.
3. Restart sessions to load the installed integration. For Codex hooks, open
   `/hooks` in Codex and trust the installed entries. If you used an older version of the notch
   with interactive replies, choose **Reinstall** and restart the relevant agent.

| Integration | Sessions it can report |
| --- | --- |
| Claude Code | Current interactive CLI sessions in Terminal.app and iTerm2 from the selected Claude profile. Hooks from the default profile report additional lifecycle events. |
| Claude Desktop | Chat, Cowork and Code conversations displayed in accessible Claude windows. Enable **Claude Desktop · Chat / Cowork / Code** and grant macOS Accessibility access to the copy of Vorssaint you use. |
| Codex | The usage tracker supplies active top-level local turns, including Codex Desktop, and reports when they finish. Codex hooks can also report waiting for input. **Monitor sessions on the shared Codex server** follows sessions loaded on an already-running local shared server. |
| OpenCode | Sessions reported by its compatible local plugin. |
| GitHub Copilot CLI | Sessions reported by its compatible CLI extension. |
| Cursor | Sessions reported by Cursor hooks. |

When monitoring starts, Vorssaint reads Claude Code’s local PID registrations and verifies the user, native process start time, controlling terminal and terminal app. An already waiting CLI shows its input alert. An already idle CLI appears silently. Other terminal sessions appear when their integration reports activity. Claude
Desktop can also discover a conversation already displayed when monitoring starts.
For a displayed Code conversation, Vorssaint matches its local session metadata
to the Claude Code hook's session ID. The card opens that window and shows
**Status unverified** until the hook reports activity.
When an integration cannot confirm the state, the row shows **Status unverified**.
Finishing a turn keeps the session available for the next one. A confirmed exit
or session-close event removes the row.

## Open a session

With shared Codex monitoring enabled, clicking a card checks the thread's
connected Codex CLI client. If a chat started in Codex Desktop and was resumed
in Terminal.app or iTerm2, the card returns to that terminal tab or pane.
Internal Guardian reviews are omitted from the list.

Click the row to bring its originating Claude Desktop window forward, open the
matching Codex chat, or select the identified tab in Terminal.app or session in
iTerm2. Selecting a session in a dedicated iTerm2 hotkey window reveals that window. For a hidden floating panel, Vorssaint can use iTerm2’s bundled `it2` utility when the iTerm2 Python API is already enabled. It matches the session identifier and terminal device before asking iTerm2 to reveal the pane.

The first click on a session for each terminal app can trigger a macOS
Automation request. Allow Vorssaint to control the named app to open its tab
or pane. If you previously denied access, use **Open Settings** on the card or
in **AI Agents** to review the grant. Installed hooks can report completion
while Automation is off. Monitoring conversations displayed in Claude Desktop
uses the separate Accessibility permission shown in its settings.

Sessions for which the integration supplies no supported destination
still show their activity, and you can acknowledge an alert on their row.

## Notifications and sounds

The session card lights up when a monitored session needs input or finishes a
task, including short tasks. Opening or acknowledging one session clears its
glow while other pending sessions stay highlighted. Enable **Question or permission needed** or **Task completed**
under **Agent sounds** to add a sound to either event. Each has its own volume,
sound and preview. The minimum duration under **When a task finishes** applies
to completion banners from the usage tracker.

You can import WAV, MP3, AIFF or M4A audio up to 10 MB and 30 seconds. The app
copies the file to its private folder. Settings backups include the sound
choice and volume. Imported audio stays on the Mac.

## Test alongside the official app

```sh
./build.sh --dev --install
open "/Applications/Vorssaint (Developer).app"
```

The Developer variant uses a separate application bundle, preferences and macOS
permission grants. Each variant has its own integration entries and local
socket. In the Developer app, enable monitoring and open two sessions. With
another app in front, let a task finish, open the session list and click the
finished row. For an input alert, leave a native question pending in a supported
agent and return to it from the list.

Run the automated session and sound checks from the repository.

```sh
./build.sh --test-suite=agent-interaction --test-suite=agent-sounds
```

## Add a terminal provider

The provider identifies the conversation and the terminal client that owns it.
Vorssaint handles the card, completion alert and return to the originating tab
or pane. Claude Code, Codex CLI, OpenCode, Copilot CLI and future terminal
providers share this behavior when their integrations supply a usable origin.

1. Register the provider in `AgentProvider`, wire its installer into **AI Agents**,
   and add its identifier to the [hook helper](../Tools/vorssaint-agent-hook.swift)
   if the integration uses it. The [OpenCode plugin](../Resources/opencode-vorssaint.mjs)
   is an example of translating native events into session updates.
2. Send a stable native `session_id` with each update. For example, a finished
   turn can send `{"hook_event_name":"SessionMonitor","session_id":"abc","status":"completed"}`
   to the helper. Reserve `ended` for a closed session. The
   [event decoder](../Sources/Vorssaint/Services/AgentInteraction/AgentSessionEventDecoder.swift)
   lists the supported states. The monitor keys each card by provider and session ID,
   so two agents can use the same directory or title.
3. Capture the origin from the interactive client. Terminal.app uses its
   controlling TTY. iTerm2 uses its native session UUID, or a separately verified
   client TTY. If a provider runs a shared daemon, resolve the client attached
   to that conversation before using its terminal identity. If the origin is
   ambiguous, keep the card available for monitoring and manual acknowledgement.
4. Route the card through the existing
   [session focus service](../Sources/Vorssaint/Services/AgentInteraction/AgentInteractionService.swift).
   It selects the matching tab or pane, handles macOS permissions, and checks
   the selection before clearing that session’s alert.

### Verify terminal navigation

Run the session tests above, then exercise the new provider alongside an existing
one on a Mac. Start both agents in the same project so the directory alone cannot
distinguish them. With another app in front, finish a turn in one agent and check
that only its card lights up. Click the two cards in the order A → B → A and
check the active tab or pane each time. Repeat in Terminal.app, in two tabs of
one iTerm2 window, and in split panes. For an iTerm2 hotkey window, hide it
before clicking and verify that it reopens on the expected pane.

| Scenario | Manual verification |
| --- | --- |
| Claude Code and Codex CLI in two tabs of the same iTerm2 window | ✅ Confirmed by the user in both directions on 2026-12-09. |
| Claude Code in a hidden floating iTerm2 window | ✅ Confirmed by the user on 2026-12-09. The Claude card lights up when the task finishes in the background. Clicking it reveals the window and selects the originating pane. |
| Switching tabs in Terminal.app | The user reported that tab switching appeared to work on 2026-12-09. ⏳ A Claude Code → Codex CLI → Claude Code round trip between two tabs of the same window still needs confirmation. |
| A new provider in Terminal.app or iTerm2 | ⏳ Repeat the checks above for that provider. |
| Two tmux panes inside one terminal tab | ⏳ Exact tmux pane selection is unimplemented and untested. To validate future support, start each agent in a different tmux pane and check the active tmux window and pane after each click. |
