# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Vorssaint

"""A local, offline macOS GUI test for answering Claude Desktop choice forms.

Run python3 Tests/ClaudeDesktopChoiceSmoke.py after ./build.sh --dev.
The signed Developer app must already have Accessibility permission.
"""

import argparse
from collections import Counter
import json
from pathlib import Path
import plistlib
import subprocess
import tempfile
import time

ROOT = Path(__file__).resolve().parents[1]
DEFAULT_APP = ROOT / "build/stage.noindex/Vorssaint (Developer).app"


def build_fixture(directory):
    app = directory / "Choice Fixture.app"
    binary = app / "Contents/MacOS/ChoiceFixture"
    binary.parent.mkdir(parents=True)
    with (app / "Contents/Info.plist").open("wb") as stream:
        plistlib.dump({
            "CFBundleIdentifier": "com.vorssaint.tests.claude-desktop-form",
            "CFBundleExecutable": binary.name,
            "CFBundlePackageType": "APPL",
            "CFBundleVersion": "1",
            "CFBundleName": "Vorssaint Choice Fixture",
            "LSUIElement": True,
        }, stream)
    subprocess.run(["swiftc", "-parse-as-library", str(ROOT / "Tests/Fixtures/ClaudeDesktopChoiceApp.swift"),
                    "-o", str(binary)], check=True)
    subprocess.run(["codesign", "--sign", "-", str(app)], check=True)
    return binary


def run(dev_app, jump=False):
    with tempfile.TemporaryDirectory(prefix="vorssaint-choice-") as temp:
        directory = Path(temp)
        fixture = build_fixture(directory)
        with subprocess.Popen([str(fixture)] + (["--jump"] if jump else [])) as process:
            try:
                events = directory / ("jump-ready" if jump else "events.json")
                deadline = time.monotonic() + 12
                while not events.exists():
                    if process.poll() is not None or time.monotonic() >= deadline:
                        raise RuntimeError("The local fixture did not publish a window")
                    time.sleep(0.05)
                output = directory / "probe.log"
                error = directory / "probe-errors.log"
                subprocess.run(["open", "-n", "-g", "-W", "--stdout", str(output), "--stderr", str(error),
                                str(dev_app), "--args", "--test-claude-desktop-jump" if jump else "--test-claude-desktop-form"], check=True, timeout=100)
                diagnostics = "\n".join(path.read_text() for path in (output, error) if path.exists())
                if jump:
                    if "SESSION JUMP OK" not in diagnostics:
                        raise RuntimeError("Failed to open the exact test session. " + diagnostics)
                    print(diagnostics.strip())
                    return
                observed = json.loads(events.read_text())
                if "and auto-advance OK" not in diagnostics:
                    raise RuntimeError("The production adapter failed the fixture test.\n" + diagnostics
                                       + "\nFixture actions: " + repr(observed))
                actions = [entry for entry in observed if entry["action"] != "ready"]
                actual = [(entry["page"], entry["action"], entry["value"]) for entry in actions]
                expected = [(1, "tree unavailable", ""), (1, "select", "systemd-boot"), (1, "selection shown", "systemd-boot"),
                            (1, "next", ""), (1, "submit", "systemd-boot"),
                            (2, "different conversation", ""), (2, "restored conversation", ""),
                            (2, "select", "Staging"), (2, "native draft cleared", ""), (2, "submit", "Staging"),
                            (3, "native draft selected", "Beta"), (3, "submit", "Beta"),
                            (4, "skip", ""), (5, "edit", "Autre réponse : été — test 🧪"),
                            (5, "previous choice cleared", "Tea"),
                            (5, "stalled next", ""),
                            (5, "submit", "Autre réponse : été — test 🧪"),
                            (7, "select", "Red"), (7, "select", "Green"), (7, "submit", "Red,Green")]
                # A multiple-choice answer with a custom entry may set the
                # native text field before or after toggling the checkboxes.
                combined = [(action, value) for page, action, value in actual if page == 6]
                combined_edits = [("select", "Red"), ("select", "Green"), ("edit", "Vert d’eau, s’il vous plaît")]
                if (not combined or combined[-1] != ("submit", "Red,Green | Vert d’eau, s’il vous plaît")
                        or Counter(combined[:-1]) != Counter(combined_edits)):
                    raise RuntimeError("Incomplete or repeated combined answer: " + repr(combined))
                if ([entry for entry in actual if entry[0] != 6] != expected
                        or any(entry["targetFrontmost"] for entry in observed)
                        or not all(entry["hidden"] for entry in actions)):
                    raise RuntimeError("Unexpected, unhidden, or foreground fixture action: " + repr(observed))
                timing = {(entry["page"], entry["action"]): entry["uptime"] for entry in actions}
                if (timing[1, "selection shown"] - timing[1, "select"] < 2 or timing[1, "submit"] - timing[1, "next"] < 4
                        or timing[2, "submit"] - timing[2, "select"] < 3):
                    raise RuntimeError("Delayed selection or page publication was skipped")
                print(diagnostics.strip())
                print("All seven pages reached the hidden app, including skip and custom text. "
                      "No extra presses or conversation composer edits were recorded.")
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
    parser.add_argument("--jump", action="store_true", help="verify opening a session and rejecting an obsolete window")
    args = parser.parse_args()
    run(args.app.resolve(), jump=args.jump)
