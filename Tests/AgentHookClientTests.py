# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Vorssaint

"""Run the compiled hook against private synthetic Unix sockets, never an agent.

Usage: python3 Tests/AgentHookClientTests.py /path/to/vorssaint-agent-hook
The caller builds the standalone helper; this suite needs only Python's stdlib.
"""

import json
import os
import pathlib
import socket
import subprocess
import sys
import tempfile
import threading
import unittest


class AgentHookClientTests(unittest.TestCase):
    binary = None

    def setUp(self):
        # sockaddr_un is short on macOS; its per-user TMPDIR can exceed the limit.
        self.temporary = tempfile.TemporaryDirectory(prefix="vorssaint-hook-", dir="/tmp")
        self.root = pathlib.Path(self.temporary.name)
        self.root.chmod(0o700)
        self.endpoint = self.root / "hook.sock"

    def tearDown(self):
        self.temporary.cleanup()

    def invoke(self, provider, body, *, event=None, environment=None, fragmented=False):
        args = [self.binary, "--socket", str(self.endpoint)]
        if provider is not None:
            args += ["--provider", provider]
        if event is not None:
            args += ["--event", event]
        env = {**os.environ, "TERM_PROGRAM": "", "ITERM_SESSION_ID": "", "TERM_SESSION_ID": ""}
        env.pop("VORSSAINT_CURSOR_ACP", None)
        env.update(environment or {})
        source = body if isinstance(body, bytes) else json.dumps(body, ensure_ascii=False).encode()
        # A separate session and piped stdio model a hook launched by a daemon:
        # no caller's controlling terminal can accidentally make focus look valid.
        with subprocess.Popen(args, stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                              stderr=subprocess.PIPE, env=env, start_new_session=True) as process:
            try:
                if fragmented:
                    for offset in range(0, len(source), 1031):
                        process.stdin.write(source[offset:offset + 1031])
                        process.stdin.flush()
                    process.stdin.close()
                    process.stdin = None
                    output, error = process.communicate(timeout=5)
                else:
                    output, error = process.communicate(source, timeout=5)
            except BaseException:
                process.kill()
                process.communicate()
                raise
        self.assertEqual(error, b"", "the hook must not log request content or diagnostics")
        return process.returncode, output

    def exchange(self, provider, body, response, *, event=None, environment=None,
                 fragmented=False, expect_connection=True, private_directory=True):
        packets, errors = [], []
        wire = response if isinstance(response, bytes) else json.dumps(response, ensure_ascii=False).encode() + b"\n"
        with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as server:
            server.bind(str(self.endpoint))
            self.endpoint.chmod(0o600)
            server.listen(1)
            server.settimeout(2 if expect_connection else 0.3)
            if not private_directory:
                self.root.chmod(0o755)

            def serve():
                try:
                    try:
                        peer, _ = server.accept()
                    except socket.timeout:
                        if expect_connection:
                            raise AssertionError("the helper did not connect to its fixture")
                        return
                    with peer:
                        peer.settimeout(2)
                        frame = bytearray()
                        while not frame.endswith(b"\n"):
                            chunk = peer.recv(4093)
                            if not chunk:
                                raise AssertionError("the helper closed before sending its event")
                            frame.extend(chunk)
                            if len(frame) > 128 * 1024 + 1:
                                raise AssertionError("the helper exceeded its wire limit")
                        packets.append(json.loads(frame))
                        width = 1933 if fragmented else max(1, len(wire))
                        for offset in range(0, len(wire), width):
                            try:
                                peer.sendall(wire[offset:offset + width])
                            except (BrokenPipeError, ConnectionResetError):
                                break  # The metadata-only client may already have released the hook.
                except BaseException as error:
                    errors.append(error)

            worker = threading.Thread(target=serve, daemon=True)
            worker.start()
            try:
                result = self.invoke(provider, body, event=event, environment=environment, fragmented=fragmented)
                worker.join(timeout=3)
                self.assertFalse(worker.is_alive(), "the fixture must finish without an open connection")
                if errors:
                    raise errors[0]
            finally:
                self.root.chmod(0o700)
        self.assertEqual(len(packets), 1 if expect_connection else 0)
        return result, packets[0] if packets else None

    @staticmethod
    def permission():
        return {"hook_event_name": "PermissionRequest", "session_id": "fixture-session",
                "tool_name": "Bash", "tool_input": {"command": "printf fixture"}}

    def test_provider_dispatch_never_returns_a_decision(self):
        hook_reply = {"hookSpecificOutput": {"hookEventName": "PermissionRequest", "decision": {"behavior": "allow"}}}
        cases = [
            (None, self.permission(), hook_reply, None),
            ("claude", self.permission(), hook_reply, None),
            ("codex", self.permission(), hook_reply, None),
            ("cursor", {"conversation_id": "fixture-session", "request_id": "rpc-1", "params": {}},
             {"outcome": {"outcome": "selected", "optionId": "allow-this"}}, "acp.session/request_permission"),
            ("opencode", {"type": "permission.asked", "properties": {"id": "r-1", "sessionID": "fixture-session"}},
             {"reply": "once"}, None),
            ("copilot", {"hook_event_name": "permission.requested", "session_id": "fixture-session", "requestId": "r-2"},
             {"kind": "approve-once"}, None),
        ]
        for provider, body, reply, event in cases:
            with self.subTest(provider=provider):
                raw = json.dumps(reply, separators=(",", ":")).encode() + b"\n"
                (status, output), packet = self.exchange(provider, body, raw, event=event)
                self.assertEqual((status, output), (0, b"{}\n"))
                self.assertEqual(packet["version"], 1)
                self.assertEqual(packet["provider"], provider or "claude")
                self.assertFalse({"tool_input", "properties", "params", "requestId"}.intersection(packet["event"]))
                self.endpoint.unlink()

    def test_absent_socket_never_approves(self):
        for provider in [None, "claude", "codex", "opencode", "copilot"]:
            with self.subTest(provider=provider):
                self.assertEqual(self.invoke(provider, self.permission()), (0, b"{}\n"))
        self.assertEqual(self.invoke("cursor", {}, event="preToolUse"), (1, b""))
        self.assertEqual(self.invoke("cursor", {}, event="SessionMonitor"), (0, b"{}\n"))

    def test_dismissal_and_malformed_responses_fall_back(self):
        for response in [b"{}\n", b"not-json\n", b"[]\n", b'{"hookSpecificOutput":{"hookEventName":"Other"}}\n']:
            with self.subTest(response=response):
                result, _ = self.exchange("codex", self.permission(), response)
                self.assertEqual(result, (0, b"{}\n"))
                self.endpoint.unlink()
        result, _ = self.exchange("cursor", {}, {}, event="acp.cursor/ask_question")
        self.assertEqual(result, (0, b"{}\n"))

    def test_cursor_acp_skips_only_ordinary_duplicate_hooks(self):
        result, _ = self.exchange("cursor", {}, {"permission": "allow"}, event="beforeShellExecution",
                                  environment={"VORSSAINT_CURSOR_ACP": "1"}, expect_connection=False)
        self.assertEqual(result, (1, b""))
        self.endpoint.unlink()
        reply = {"outcome": {"outcome": "accepted"}}
        result, packet = self.exchange("cursor", {}, reply, event="acp.cursor/create_plan",
                                       environment={"VORSSAINT_CURSOR_ACP": "1"})
        self.assertEqual(result[0], 0)
        self.assertEqual(json.loads(result[1]), {})
        self.assertEqual(packet["event"]["hook_event_name"], "acp.cursor/create_plan")

    def test_codex_daemon_does_not_reuse_stale_iterm_identity(self):
        result, packet = self.exchange("codex", self.permission(), {}, environment={
            "TERM_PROGRAM": "iTerm.app", "ITERM_SESSION_ID": "w1t0p0:AAAAAAAA-BBBB-CCCC-DDDD-EEEEEEEEEEEE"})
        self.assertEqual(result, (0, b"{}\n"))
        self.assertEqual(packet["origin"]["terminal"], "")
        self.assertEqual(packet["origin"]["terminal_session"], "")
        self.assertFalse(packet["origin"]["tty"].startswith("/dev/ttys"))

    def test_lifecycle_payload_is_minimal_and_keeps_subagent_scope(self):
        events = ["SessionStart", "Interrupt", "UserPromptSubmit", "PostToolUse", "PostToolUseFailure",
                  "Stop", "SubagentStop", "StopFailure", "SessionEnd"]
        for provider in ["claude", "codex"]:
            for event in events:
                with self.subTest(provider=provider, event=event):
                    body = {"hook_event_name": event, "session_id": "root", "agent_id": "child",
                            "prompt": "synthetic secret", "last_assistant_message": "private fixture",
                            "tool_input": {"password": "synthetic password"}, "tool_response": "private fixture"}
                    _, packet = self.exchange(provider, body, {})
                    self.assertEqual(packet["event"], {"hook_event_name": event, "session_id": "root", "agent_id": "child"})
                    self.assertNotIn("secret", json.dumps(packet))
                    self.assertNotIn("password", json.dumps(packet))
                    self.endpoint.unlink()

    def test_fragmented_large_unicode_input_and_response(self):
        body = {"type": "question.asked", "properties": {"sessionID": "fixture", "id": "large",
                "message": "entrée🧩" * 7000}}
        reply = {"answers": [["réponse🧩" * 11000]]}
        result, packet = self.exchange("opencode", body, reply, fragmented=True)
        self.assertEqual(result[0], 0)
        self.assertEqual(json.loads(result[1]), {})
        self.assertEqual(packet["event"], {"type": "question.asked", "session_id": "fixture"})

    def test_monitor_metadata_verifies_its_own_calling_process(self):
        body = {"hook_event_name": "SessionMonitor", "session_id": "session", "status": "working",
                "cwd": "/tmp/project", "title": "Fixture", "detail": "Read", "process_id": os.getpid()}
        _, packet = self.exchange("copilot", body, {})
        self.assertEqual(packet["event"], {k: v for k, v in body.items() if k != "process_id"})
        self.assertEqual(packet["process"]["pid"], os.getpid())
        self.assertGreater(packet["process"]["started_at"], 0)
        self.endpoint.unlink()
        body["process_id"] = 1
        _, unrelated = self.exchange("copilot", body, {})
        self.assertNotIn("process", unrelated)

    def test_ordinary_tool_monitor_does_not_forward_private_arguments(self):
        body = {"hook_event_name": "PreToolUse", "session_id": "fixture", "cwd": "/tmp/project",
                "tool_name": "Bash", "tool_input": {"command": "private fixture"}}
        _, packet = self.exchange("claude", body, {})
        self.assertEqual(packet["event"], {key: value for key, value in body.items() if key != "tool_input"})
        self.assertNotIn("private fixture", json.dumps(packet))

    def test_oversized_and_invalid_inputs_never_reach_listener(self):
        for body in [b"x" * (128 * 1024 + 1), b"{bad-json", b"[]"]:
            with self.subTest(size=len(body)):
                result, _ = self.exchange("codex", body, {}, expect_connection=False)
                self.assertEqual(result, (0, b"{}\n"))
                self.endpoint.unlink()

    def test_public_socket_directory_is_rejected(self):
        result, _ = self.exchange("codex", self.permission(), {}, expect_connection=False, private_directory=False)
        self.assertEqual(result, (0, b"{}\n"))


if __name__ == "__main__":
    if len(sys.argv) != 2 or not pathlib.Path(sys.argv[1]).is_file():
        raise SystemExit("Usage: python3 Tests/AgentHookClientTests.py /path/to/vorssaint-agent-hook")
    AgentHookClientTests.binary = str(pathlib.Path(sys.argv[1]).resolve())
    unittest.main(argv=[sys.argv[0]], verbosity=2)
