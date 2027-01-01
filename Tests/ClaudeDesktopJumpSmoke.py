# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Vorssaint

"""A local macOS GUI test for observing and opening Claude Desktop conversations.

Run python3 Tests/ClaudeDesktopJumpSmoke.py after ./build.sh --dev.
The signed Developer app must already have Accessibility permission.
"""

import argparse
from pathlib import Path
import plistlib
import subprocess
import tempfile
import time

ROOT = Path(__file__).resolve().parents[1]
DEFAULT_APP = ROOT / "build/stage.noindex/Vorssaint (Developer).app"


def build_fixture(directory):
    app = directory / "Jump Fixture.app"
    binary = app / "Contents/MacOS/JumpFixture"
    binary.parent.mkdir(parents=True)
    with (app / "Contents/Info.plist").open("wb") as stream:
        plistlib.dump({
            "CFBundleIdentifier": "com.vorssaint.tests.claude-desktop-jump",
            "CFBundleExecutable": binary.name,
            "CFBundlePackageType": "APPL",
            "CFBundleVersion": "1",
            "CFBundleName": "Vorssaint Jump Fixture",
            "LSUIElement": True,
        }, stream)
    subprocess.run(["swiftc", "-parse-as-library", str(ROOT / "Tests/Fixtures/ClaudeDesktopJumpApp.swift"),
                    "-o", str(binary)], check=True)
    subprocess.run(["codesign", "--sign", "-", str(app)], check=True)
    return binary


def run(dev_app):
    with tempfile.TemporaryDirectory(prefix="vorssaint-jump-") as temp:
        directory = Path(temp)
        fixture = build_fixture(directory)
        with subprocess.Popen([str(fixture)]) as process:
            try:
                ready = directory / "jump-ready"
                deadline = time.monotonic() + 12
                while not ready.exists():
                    if process.poll() is not None or time.monotonic() >= deadline:
                        raise RuntimeError("The local fixture did not publish a window")
                    time.sleep(0.05)
                output = directory / "probe.log"
                error = directory / "probe-errors.log"
                subprocess.run(["open", "-n", "-g", "-W", "--stdout", str(output), "--stderr", str(error),
                                str(dev_app), "--args", "--test-claude-desktop-jump"], check=True, timeout=100)
                diagnostics = "\n".join(path.read_text() for path in (output, error) if path.exists())
                if "SESSION JUMP OK" not in diagnostics:
                    raise RuntimeError("Failed to observe or open the exact test session. " + diagnostics)
                print(diagnostics.strip())
            finally:
                if process.poll() is None:
                    process.terminate()
                    try:
                        process.wait(timeout=5)
                    except subprocess.TimeoutExpired:
                        process.kill()


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--app", type=Path, default=DEFAULT_APP)
    args = parser.parse_args()
    run(args.app.resolve())
