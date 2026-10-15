# Claude transcripts without process records

Both fixtures are synthetic Claude Code JSONL with redaction placeholders, not
captures from a real session. `ClaudeDayflowSynthetic.jsonl` reconstructs the
background-call scenario described in issue #2666: the transcript stops after
a tool result, without a turn-ending marker. The issue contains no actual trace.

`ClaudeHeadlessActiveSynthetic.jsonl` models a CLI session that still has work to
do. Tests append its rows in stages, including a tool-progress write that does not
produce a usage event. Neither session has a PID record in the test registry.
