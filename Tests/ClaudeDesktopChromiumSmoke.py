# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Vorssaint

"""Run a two-page background AX test using an isolated Chrome for Testing profile.

    ./build.sh --dev
    python3 Tests/ClaudeDesktopChromiumSmoke.py --chromium "/path/to/Google Chrome for Testing.app"
"""

import argparse
from contextlib import ExitStack
from ClaudeDesktopChoiceSmoke import build_fixture
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import json
from pathlib import Path
import subprocess
import tempfile
import threading
import time

ROOT = Path(__file__).resolve().parents[1]
ROUTE = "/chat/204c3d51-d035-4d06-9324-5940372abc09"


def run(chromium, dev_app, mode):
    page = (ROOT / "Tests/Fixtures/ClaudeDesktopChromiumForm.html").read_bytes()
    page = page.replace(b"__FIXTURE_MODE__", mode.encode())
    events = []
    ready = threading.Event()
    event_lock = threading.Lock()

    class Handler(BaseHTTPRequestHandler):
        def do_GET(self):
            if self.path != ROUTE:
                self.send_error(404)
                return
            self.send_response(200)
            self.send_header("Content-Type", "text/html; charset=utf-8")
            self.end_headers()
            self.wfile.write(page)

        def do_POST(self):
            length = int(self.headers.get("Content-Length", "0"))
            if self.path != "/events" or not 1 <= length <= 1024:
                self.send_error(400)
                return
            item = json.loads(self.rfile.read(length))
            with event_lock:
                events.append(item)
                pending = directory / "visibility.tmp"
                pending.write_text(item["visibility"])
                pending.replace(directory / "visibility")
                if item["action"] == "renderer-advanced":
                    (directory / "renderer-advanced").touch()
            if item["action"] == "ready":
                ready.set()
            self.send_response(204)
            self.end_headers()

        def log_message(self, *args):
            pass

    with ThreadingHTTPServer(("127.0.0.1", 0), Handler) as server, tempfile.TemporaryDirectory() as temp:
        threading.Thread(target=server.serve_forever, daemon=True).start()
        port = server.server_address[1]
        directory = Path(temp)
        binary = chromium / "Contents/MacOS/Google Chrome for Testing"
        focus_app = build_fixture(directory)
        flags = ["--user-data-dir=" + str(directory / "profile"), "--no-first-run", "--no-default-browser-check",
                 "--disable-background-networking", "--disable-sync", "--no-proxy-server",
                 "--host-resolver-rules=MAP * ~NOTFOUND, EXCLUDE 127.0.0.1",
                 "--window-size=480,320", "--window-position=120,160",
                 "--force-renderer-accessibility", "--app=http://127.0.0.1:" + str(port) + ROUTE]
        with ExitStack() as processes:
            browser = processes.enter_context(subprocess.Popen([str(binary), *flags], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL))
            try:
                if not ready.wait(12):
                    raise RuntimeError("Chrome for Testing did not load its local fixture")
                focus = processes.enter_context(subprocess.Popen([str(focus_app), "--cover-window", str(directory)]))
                processes.callback(focus.terminate)
                deadline = time.monotonic() + 8
                while not (directory / "focus-ready").exists():
                    if focus.poll() is not None or time.monotonic() >= deadline:
                        raise RuntimeError("The focus fixture did not launch")
                    time.sleep(0.05)
                output, error = directory / "probe.log", directory / "error.log"
                subprocess.run(["open", "-g", "-n", "-W", "--env", "VORSSAINT_FOCUS_FIXTURE_PID=" + str(focus.pid), "--env", "VORSSAINT_CHROMIUM_FIXTURE=" + str(directory), "--stdout", str(output), "--stderr", str(error), str(dev_app),
                                "--args", "--test-claude-chromium-form", str(browser.pid), str(port), mode],
                               check=True, timeout=65)
                diagnostics = output.read_text() if output.exists() else ""
                if "Chromium confirmed page two" not in diagnostics:
                    raise RuntimeError(diagnostics + (error.read_text() if error.exists() else "") + repr(events))
                actions = [x for x in events if x["action"] in {"edit", "advance"}]
                expected = [] if mode == "refresh" else [("edit", "je dirais systemd"), ("advance", "je dirais systemd")]
                if [(x["action"], x["value"]) for x in actions] != expected:
                    raise RuntimeError("Unexpected questionnaire actions: " + repr(events))
                if actions and actions[0]["focused"]:
                    raise RuntimeError("The browser received the initial edit in the foreground")
                if mode == "background" and any(x["focused"] for x in actions):
                    raise RuntimeError("Ordinary delivery revealed the browser")
                if mode == "occluded" and actions[0]["visibility"] != "hidden":
                    raise RuntimeError("The test edited a visible renderer")
                print(diagnostics.strip())
                print(mode + ": " + ", ".join(x["action"] + " while " + x["visibility"] for x in actions))
            finally:
                browser.terminate()
                try:
                    browser.wait(timeout=5)
                except subprocess.TimeoutExpired:
                    browser.kill()
                server.shutdown()


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--chromium", type=Path, required=True)
    parser.add_argument("--app", type=Path, default=ROOT / "build/stage.noindex/Vorssaint (Developer).app")
    parser.add_argument("--mode", choices=["background", "occluded", "refresh"], default="occluded")
    args = parser.parse_args()
    run(args.chromium.resolve(), args.app.resolve(), args.mode)
