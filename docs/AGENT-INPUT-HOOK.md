# Claude Code hook: "waiting for you"

Claude Code writes nothing to its logs when it stops for a question or a
permission, so the island learns it from a hook. Vorssaint hears the hook only
while the AI section reads, and only for the Claude profile chosen in
Settings → AI Agents.

## Set up

1. Save this script as `~/.claude/hooks/vorssaint-alert.sh` (for another
   profile, inside that profile's folder):

   ```sh
   #!/bin/sh
   # $1 is "question" or "permission". CLAUDE_CONFIG_DIR names the profile;
   # it is empty for the usual login.
   exec osascript -l JavaScript -e 'function run(argv) { ObjC.import("Foundation");
     $.NSDistributedNotificationCenter.defaultCenter.postNotificationNameObjectUserInfoDeliverImmediately(
       $("com.vorssaint.agent-input"), $(argv[0]), $({ profile: argv[1] }), true) }' "$1" "${CLAUDE_CONFIG_DIR:-}"
   ```

2. Add the two hooks to that profile's `settings.json`
   (`~/.claude/settings.json` for the usual login, `$CLAUDE_CONFIG_DIR/settings.json`
   for another), next to any hooks already there:

   ```json
   "hooks": {
     "PreToolUse": [{ "matcher": "AskUserQuestion", "hooks": [{ "type": "command", "command": "/bin/sh ~/.claude/hooks/vorssaint-alert.sh question", "async": true }] }],
     "Notification": [{ "matcher": "permission_prompt", "hooks": [{ "type": "command", "command": "/bin/sh ~/.claude/hooks/vorssaint-alert.sh permission", "async": true }] }]
   }
   ```

   For another profile, point `command` at the script in that profile's folder.

The script sends only the kind of wait and the profile folder: never a prompt,
a project or a file name.

## Remove

Delete the two entries above from `settings.json` and delete
`vorssaint-alert.sh`. Nothing else was changed.
