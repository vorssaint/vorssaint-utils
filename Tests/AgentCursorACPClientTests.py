# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Vorssaint

"""Exercise the optional native client with fake ACP/helper processes only."""
import json
import os
import pathlib
import selectors
import subprocess
import sys
import tempfile
import time

AGENT = r'''
import json, os, sys
mode = os.environ["VORSSAINT_ACP_FIXTURE"]
assert os.environ.get("VORSSAINT_CURSOR_ACP") == "1"
session = "resume-id" if mode == "resume" else "test-session"
prompt_id = None
def send(value):
    print(json.dumps({"jsonrpc":"2.0", **value}), flush=True)
def result(request, body): send({"id":request["id"], "result":body})
def permission():
    send({"id":0,"method":"session/request_permission","params":{
      "sessionId":session,"toolCall":{"toolCallId":"tool-1","title":"Read fixture","rawInput":{"path":"fixture"}},
      "options":[{"optionId":"permit-this","kind":"allow_once","name":"Allow once"},
                 {"optionId":"deny-this","kind":"reject_once","name":"Reject once"}]}})
for line in sys.stdin:
    message = json.loads(line)
    method = message.get("method")
    if method == "initialize":
        assert message["params"]["clientCapabilities"] == {"fs":{"readTextFile":False,"writeTextFile":False},"terminal":False}
        result(message,{"protocolVersion":1,"agentCapabilities":{"loadSession":mode != "unsupported"}})
    elif method == "authenticate":
        assert message["params"] == {"methodId":"cursor_login"}
        result(message,{})
    elif method in ["session/new","session/load"]:
        assert (method == "session/load") == (mode == "resume")
        if mode == "resume": assert message["params"]["sessionId"] == session
        assert message["params"]["mcpServers"] == []
        result(message,{"sessionId":session})
    elif method == "session/prompt":
        assert message["params"]["sessionId"] == session
        prompt_id = message["id"]
        send({"method":"session/update","params":{"sessionId":session,"update":{
          "sessionUpdate":"agent_message_chunk","content":{"type":"text","text":"fixture stream\u001b[31m"}}}})
        permission()
    elif method == "session/cancel":
        assert message["params"]["sessionId"] == session
        send({"id":prompt_id,"result":{"stopReason":"cancelled"}})
    elif "result" in message:
        body = message["result"]["outcome"]
        if mode == "cancel":
            assert body == {"outcome":"cancelled"}
            continue
        if message["id"] == 0:
            assert body == {"outcome":"selected","optionId":"deny-this" if mode == "fallback" else "permit-this"}, body
            send({"id":"question-id","method":"cursor/ask_question","params":{"toolCallId":"tool-q","title":"Fixture choice",
                "questions":[{"id":"q-one","prompt":"First choice","options":[{"id":"first","label":"One"},{"id":"second","label":"Two"}]},
                  {"id":"q-two","prompt":"Multiple choices","allowMultiple":True,"options":[{"id":"a","label":"A"},{"id":"b","label":"B"}]}]}})
        elif message["id"] == "question-id":
            if mode in ["skip-island", "skip-terminal"]:
                assert body == {"outcome":"skipped"}, body
            else:
                assert body == {"outcome":"answered","answers":[{"questionId":"q-one","selectedOptionIds":["second" if mode == "fallback" else "first"]},
                  {"questionId":"q-two","selectedOptionIds":["a","b"]}]}, body
            send({"id":13,"method":"cursor/create_plan","params":{"toolCallId":"tool-plan","name":"Fixture plan","plan":"Only synthetic actions","todos":[]}})
        elif message["id"] == 13:
            assert body == {"outcome":"rejected" if mode == "fallback" else "accepted"}
            send({"id":prompt_id,"result":{"stopReason":"end_turn"}})
'''

HELPER = r'''
import json, os, sys, time
event = json.load(sys.stdin)
if event.get("hook_event_name") == "SessionMonitor":
    assert event["session_id"] in ["test-session", "resume-id"]
    assert event["status"] in ["opened", "working", "waiting", "idle", "completed", "ended"]
    # A slow observer can leave several intermediate events queued as the
    # one-shot client exits. Completion and closure must still arrive in order.
    if os.environ["VORSSAINT_ACP_FIXTURE"] == "resume":
        time.sleep(0.4)
    with open(os.environ["VORSSAINT_MONITOR_LOG"], "a") as stream:
        stream.write(json.dumps(event) + "\n")
    print("{}")
    sys.exit(0)
raise AssertionError("Only lifecycle metadata may reach the monitor")
'''


def executable(path, source):
    path.write_text(f"#!{sys.executable}\n" + source)
    path.chmod(0o700)


def run(binary, agent, helper, mode, steps=(), resume=False):
    arguments = [binary, "--agent", str(agent), "--helper", str(helper), "--prompt", "Synthetic fixture"]
    if resume:
        arguments += ["--resume", "resume-id"]
    monitor_log = agent.parent / ("monitor-" + mode + ".jsonl")
    environment = {**os.environ, "VORSSAINT_ACP_FIXTURE": mode, "VORSSAINT_MONITOR_LOG": str(monitor_log)}
    process = subprocess.Popen(arguments, stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                               stderr=subprocess.PIPE, env=environment)
    output = b""
    selector = selectors.DefaultSelector()
    selector.register(process.stdout, selectors.EVENT_READ)
    started = time.monotonic()
    pending = list(steps)
    try:
        while process.poll() is None:
            if time.monotonic() - started > 15:
                raise AssertionError(f"Fixture timeout ({mode}): {output!r}")
            for key, _ in selector.select(0.2):
                chunk = os.read(key.fd, 65536)
                if not chunk:
                    selector.unregister(key.fileobj)
                    continue
                output += chunk
                if pending and pending[0][0].encode() in output:
                    _, answer = pending.pop(0)
                    process.stdin.write((answer + "\n").encode())
                    process.stdin.flush()
                    output += b"\n[fixture input]\n"
        output += process.stdout.read()
        error = process.stderr.read()
        expected = 1 if mode == "unsupported" else 0
        assert process.returncode == expected, (mode, output, error)
        assert not pending, (mode, pending, output)
        assert b"\x1b" not in output, "untrusted terminal escapes must be removed"
        if mode != "unsupported":
            assert b"fixture stream" in output
        if mode == "cancel": assert b"[cancelled]" in output
        if mode in ["bridge", "resume", "cancel", "takeover"]:
            metadata = [json.loads(line) for line in monitor_log.read_text().splitlines()]
            assert metadata[0]["status"] == "opened" and metadata[-1]["status"] == "ended", metadata
            assert any(event["status"] == "working" for event in metadata)
            assert any(event["status"] == "waiting" for event in metadata)
            if mode in ["bridge", "resume"]:
                assert [event["status"] for event in metadata[-2:]] == ["completed", "ended"], metadata
            assert all(event["process_id"] == process.pid for event in metadata)
            assert "Synthetic fixture" not in json.dumps(metadata), "monitoring must not send user prompts"
    finally:
        if process.poll() is None:
            process.kill()
        process.wait()
        selector.close()
    return output


if __name__ == "__main__":
    if len(sys.argv) != 2:
        raise SystemExit("Usage: python3 Tests/AgentCursorACPClientTests.py /path/to/vorssaint-cursor")
    with tempfile.TemporaryDirectory(prefix="vorssaint-cursor-fixture-") as directory:
        root = pathlib.Path(directory)
        agent, helper = root / "agent", root / "helper"
        executable(agent, AGENT)
        executable(helper, HELPER)
        native_steps = [("Choose a number", "1"), ("First choice", "1"),
                        ("Multiple choices", "1,2"), ("Accept this plan", "yes")]
        run(sys.argv[1], agent, helper, "bridge", native_steps)
        run(sys.argv[1], agent, helper, "resume", native_steps, resume=True)
        run(sys.argv[1], agent, helper, "unsupported", resume=True)
        run(sys.argv[1], agent, root / "missing-helper", "fallback", [
            ("Choose a number", "invalid"),
            ("No decision sent", "2"),
            ("First choice", "2"),
            ("Multiple choices", "1,2"),
            ("Accept this plan", "no"),
        ])
        run(sys.argv[1], agent, helper, "cancel", [("Choose a number", "/cancel")])
        run(sys.argv[1], agent, root / "missing-helper", "skip-terminal", [
            ("Choose a number", "1"),
            ("/skip skips all questions", "/skip"),
            ("Accept this plan", "yes"),
        ])
    print("Cursor ACP fake-process tests passed")
