# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Vorssaint

"""Run the compiled hook against private synthetic Unix sockets, never an agent.

Usage: python3 Tests/AgentHookClientTests.py /path/to/vorssaint-agent-hook
The caller builds the standalone helper. Named client fixtures use the macOS C compiler.
"""

import fcntl
import json
import os
import pathlib
import plistlib
import socket
import subprocess
import sys
import tempfile
import termios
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

    def invoke(self, provider, body, *, event=None, environment=None, fragmented=False, terminal=None):
        args = [self.binary, "--socket", str(self.endpoint)]
        if provider is not None:
            args += ["--provider", provider]
        if event is not None:
            args += ["--event", event]
        inherited = ()
        if terminal:
            slave, mode = terminal
            inherited = (slave,)
            args = [sys.executable, __file__, "--fixture-terminal", str(slave), mode, *args]
        env = {**os.environ, "TERM_PROGRAM": "", "ITERM_SESSION_ID": "", "TERM_SESSION_ID": ""}
        env.pop("VORSSAINT_CURSOR_ACP", None)
        env.update(environment or {})
        source = body if isinstance(body, bytes) else json.dumps(body, ensure_ascii=False).encode()
        # A separate session and piped stdio model a hook launched by a daemon:
        # no caller's controlling terminal can accidentally make focus look valid.
        with subprocess.Popen(args, stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                              stderr=subprocess.PIPE, env=env, start_new_session=True, pass_fds=inherited) as process:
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
                 fragmented=False, expect_connection=True, private_directory=True, terminal=None):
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
                result = self.invoke(provider, body, event=event, environment=environment,
                                     fragmented=fragmented, terminal=terminal)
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

    def fixture_terminal(self):
        master, slave = os.openpty()
        self.addCleanup(os.close, master)
        self.addCleanup(os.close, slave)
        return slave

    def fixture_owner(self, relative_path):
        executable = self.root / relative_path
        executable.parent.mkdir(parents=True, exist_ok=True)
        # proc_pidpath resolves symlinks and script interpreters. Build a small
        # native parent so that the helper observes the real executable name.
        source = b"""
        #include <sys/wait.h>
        #include <unistd.h>
        int main(int argc, char **argv) {
            if (argc < 3) return 1;
            pid_t child = fork();
            if (child == 0) {
                if (argv[1][0] == 'd' && setsid() < 0) return 1;
                execv(argv[2], argv + 2);
                _exit(1);
            }
            int status;
            if (child < 0 || waitpid(child, &status, 0) < 0 || !WIFEXITED(status)) return 1;
            return WEXITSTATUS(status);
        }
        """
        subprocess.run(["/usr/bin/cc", "-x", "c", "-", "-o", str(executable)], input=source, check=True)
        return str(executable)

    def test_daemons_do_not_reuse_stale_iterm_identity(self):
        slave = self.fixture_terminal()
        for provider in ["codex", "claude", "cursor", "opencode", "copilot", "fixture-provider"]:
            with self.subTest(provider=provider):
                result, packet = self.exchange(provider, self.permission(), {}, terminal=(slave, "stderr"),
                    environment={"TERM_PROGRAM": "iTerm.app", "ITERM_SESSION_ID": "w1t0p0:AAAAAAAA-BBBB-CCCC-DDDD-EEEEEEEEEEEE"})
                self.assertEqual(result, (0, b"{}\n"))
                self.assertEqual(packet["provider"], provider)
                self.assertEqual(packet["origin"], {"terminal": "", "tty": "", "terminal_session": ""})
                self.endpoint.unlink()

    def test_interactive_hook_with_piped_stdio_preserves_its_controlling_tty(self):
        guid = "AAAAAAAA-BBBB-CCCC-DDDD-EEEEEEEEEEEE"
        for provider, terminal, variables in [
            ("claude", "Apple_Terminal", {}),
            ("codex", "iTerm.app", {"ITERM_SESSION_ID": "w1t0p0:" + guid}),
            ("fixture-provider", "iTerm.app", {"TERM_SESSION_ID": guid}),
        ]:
            with self.subTest(provider=provider):
                slave = self.fixture_terminal()
                tty = os.ttyname(slave)
                _, packet = self.exchange(provider, self.permission(), {}, terminal=(slave, "interactive"),
                    environment={"TERM_PROGRAM": terminal, **variables})
                self.endpoint.unlink()
                self.assertEqual(packet["origin"], {"terminal": terminal, "tty": tty,
                                                    "terminal_session": guid if variables else ""})

    def test_opencode_server_has_no_client_identity_and_tui_can_launch_detached_hooks(self):
        slave = self.fixture_terminal()
        body = {"hook_event_name": "SessionMonitor", "session_id": "fixture", "status": "working"}
        env = {"TERM_PROGRAM": "Apple_Terminal"}
        server_owner = self.fixture_owner("opencode")
        _, server = self.exchange("opencode", body, {}, terminal=(slave, server_owner), environment=env)
        self.assertNotIn("process", server)
        self.assertEqual(server["origin"], {"terminal": "", "tty": "", "terminal_session": ""})
        self.endpoint.unlink()
        slave = self.fixture_terminal()
        tty = os.ttyname(slave)
        _, client = self.exchange("opencode", body, {}, terminal=(slave, "detached-hook"), environment=env)
        self.assertGreater(client["process"]["pid"], 1)
        self.assertEqual(client["origin"], {"terminal": "Apple_Terminal", "tty": tty, "terminal_session": ""})

    def test_detached_hook_recognizes_native_versioned_claude_owner(self):
        slave = self.fixture_terminal()
        tty = os.ttyname(slave)
        owner = self.fixture_owner("claude/versions/2.1.0")
        _, packet = self.exchange("claude", self.permission(), {}, terminal=(slave, owner),
                                  environment={"TERM_PROGRAM": "Apple_Terminal"})
        self.assertGreater(packet["process"]["pid"], 1)
        self.assertEqual(packet["origin"], {"terminal": "Apple_Terminal", "tty": tty, "terminal_session": ""})

    def test_only_the_desktop_apps_own_sidecar_reports_desktop_origin(self):
        body = {"hook_event_name": "SessionMonitor", "session_id": "ses_local",
                "status": "working", "source_app": "ai.opencode.desktop"}
        app = self.fixture_owner("OpenCode.app/Contents/MacOS/OpenCode")
        sidecar = self.fixture_owner("OpenCode.app/Contents/MacOS/opencode-cli")
        (pathlib.Path(app).parents[1] / "Info.plist").write_bytes(plistlib.dumps({
            "CFBundleIdentifier": "ai.opencode.desktop", "CFBundleExecutable": "OpenCode",
            "CFBundlePackageType": "APPL",
        }))
        for owner, expected in [(None, False), (sidecar, False), (app, True)]:
            with self.subTest(owner=owner):
                terminal = (self.fixture_terminal(), owner) if owner else None
                _, packet = self.exchange("opencode", body, {}, terminal=terminal)
                self.assertEqual(packet["event"].get("source_app"), body["source_app"] if expected else None)
                self.assertNotIn("process", packet)
                self.endpoint.unlink()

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

    def test_claude_stop_reports_only_whether_work_remains(self):
        body = {"hook_event_name": "Stop", "session_id": "root"}
        task = {"type": "monitor", "status": "running", "command": "private", "description": "private"}
        cron = {"recurring": False, "prompt": "private"}
        for provider, tasks, crons, pending in [
                (None, [task], [], True), ("claude", [], [cron], True),
                ("claude", [], [], False), ("codex", [task], [cron], False)]:
            with self.subTest(provider=provider, pending=pending):
                _, packet = self.exchange(provider, dict(body, background_tasks=tasks, session_crons=crons,
                                          has_pending_work=True, last_assistant_message="private"), {})
                self.assertEqual(packet["event"], dict(body, has_pending_work=True) if pending else body)
                self.assertNotIn("private", json.dumps(packet))
                self.endpoint.unlink()

    def test_large_claude_answer_still_delivers_the_small_stop_event(self):
        body = {"hook_event_name": "Stop", "session_id": "root"}
        _, packet = self.exchange("claude", dict(body, last_assistant_message="x" * (150 * 1024)), {})
        self.assertEqual(packet["event"], body)

    def test_opencode_child_and_permission_flags_are_scoped(self):
        body = {"hook_event_name": "SessionMonitor", "session_id": "ses_local",
                "status": "waiting", "is_subagent": True, "permission_only": True}
        _, packet = self.exchange("opencode", dict(body, parentID="private", tool_input="private"), {})
        self.assertEqual(packet["event"], body)
        self.endpoint.unlink()
        _, packet = self.exchange("claude", body, {})
        self.assertNotIn("is_subagent", packet["event"])
        self.assertNotIn("permission_only", packet["event"])
        self.endpoint.unlink()
        _, packet = self.exchange("opencode", dict(body, status="completed", is_subagent="private"), {})
        self.assertNotIn("permission_only", packet["event"])
        self.assertNotIn("is_subagent", packet["event"])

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
    if sys.argv[1:2] == ["--fixture-terminal"]:
        # This process is already in its own session. The inherited FD always
        # refers to a private fixture PTY, and the hook keeps its normal pipes.
        slave, mode, args = int(sys.argv[2]), sys.argv[3], sys.argv[4:]
        if mode == "stderr":
            os.dup2(slave, 2)
        else:
            fcntl.ioctl(slave, termios.TIOCSCTTY, 0)
        os.close(slave)
        if mode == "detached-hook":
            body = json.load(sys.stdin)
            body["process_id"] = os.getpid()
            raise SystemExit(subprocess.run(args, input=json.dumps(body).encode(), start_new_session=True).returncode)
        if os.path.isabs(mode):
            if pathlib.Path(mode).name == "OpenCode":
                sidecar = str(pathlib.Path(mode).with_name("opencode-cli"))
                os.execv(mode, [mode, "attached", sidecar, "attached", *args])
            attachment = "attached" if pathlib.Path(mode).name == "opencode" else "detached"
            os.execv(mode, [mode, attachment, *args])
        os.execv(args[0], args)
    if len(sys.argv) != 2 or not pathlib.Path(sys.argv[1]).is_file():
        raise SystemExit("Usage: python3 Tests/AgentHookClientTests.py /path/to/vorssaint-agent-hook")
    AgentHookClientTests.binary = str(pathlib.Path(sys.argv[1]).resolve())
    unittest.main(argv=[sys.argv[0]], verbosity=2)
