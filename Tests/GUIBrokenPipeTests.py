# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Vorssaint

"""Exercise the GUI's process setup without starting AppKit or user services."""

import pathlib
import signal
import subprocess
import tempfile


def main():
    root = pathlib.Path(__file__).resolve().parents[1]
    startup = (root / "Sources/Vorssaint/main.swift").read_text()
    # Use only the GUI path, after the last command-line probe returns.
    before_app, _ = startup.split("let app = NSApplication.shared", 1)
    _, gui_setup = before_app.rsplit("\n#endif\n", 1)
    probe = """
import Darwin
if CommandLine.arguments.last == "child" {
    raise(SIGPIPE)
    exit(42)
}
signal(SIGPIPE, SIG_DFL)
""" + gui_setup + """
var fds: [Int32] = [-1, -1]
guard pipe(&fds) == 0, close(fds[0]) == 0 else { exit(1) }
var byte: UInt8 = 0
guard write(fds[1], &byte, 1) == -1, errno == EPIPE else { exit(2) }
close(fds[1])
if CommandLine.arguments.last == "exec" {
    let path = CommandLine.arguments[0]
    var child = [strdup(path), strdup("child"), nil]
    execv(path, &child)
    exit(3)
}
"""
    with tempfile.TemporaryDirectory() as directory:
        binary = pathlib.Path(directory) / "pipe-probe"
        subprocess.run(["swiftc", "-module-cache-path", directory, "-", "-o", binary],
                       input=probe, text=True, check=True)
        subprocess.run([binary], check=True)
        child = subprocess.run([binary, "exec"])
        if child.returncode != -signal.SIGPIPE:
            raise RuntimeError(f"executed child retained the GUI signal handler ({child.returncode})")
    print("GUI BROKEN PIPE TESTS OK")


if __name__ == "__main__":
    main()
