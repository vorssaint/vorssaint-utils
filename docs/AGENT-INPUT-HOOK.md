# Claude Code hook: "waiting for you"

Claude Code keeps a small record of each running session in
`~/.claude/sessions/<pid>.json` (in the profile's folder for another profile).
When its `status` turns to `waiting`, as on a permission prompt, the island says
that Claude needs you. Nothing has to be installed for that.

A question asked with `AskUserQuestion` or a plan shown with `ExitPlanMode` does
not always reach that record, so the island learns it from a hook. Vorssaint
hears both only while the AI section reads, and only for the Claude profile
chosen in Settings → AI Agents. A question and the record turning to `waiting`
right after it are announced once.

## Set up

1. Save this script as `~/.claude/hooks/vorssaint-alert.sh` (for another
   profile, inside that profile's folder):

   ```sh
   #!/bin/sh
   # $1 is "question". CLAUDE_CONFIG_DIR names the profile;
   # it is empty for the usual login.
   exec osascript -l JavaScript -e 'function run(argv) { ObjC.import("Foundation");
     $.NSDistributedNotificationCenter.defaultCenter.postNotificationNameObjectUserInfoDeliverImmediately(
       $("com.vorssaint.agent-input"), $(argv[0]), $({ profile: argv[1] }), true) }' "$1" "${CLAUDE_CONFIG_DIR:-}"
   ```

2. Add the hook to that profile's `settings.json`
   (`~/.claude/settings.json` for the usual login, `$CLAUDE_CONFIG_DIR/settings.json`
   for another), next to any hooks already there:

   ```json
   "hooks": {
     "PreToolUse": [{ "matcher": "AskUserQuestion|ExitPlanMode", "hooks": [{ "type": "command", "command": "/bin/sh ~/.claude/hooks/vorssaint-alert.sh question", "async": true }] }]
   }
   ```

   For another profile, point `command` at the script in that profile's folder.

The script sends only the kind of wait and the profile folder: never a prompt,
a project or a file name.

## Remove

Delete the entry above from `settings.json` and delete
`vorssaint-alert.sh`. Nothing else was changed.
