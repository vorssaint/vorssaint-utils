// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// Puts hidden icons back if the app disappears without quitting. As with the
/// pointer and keyboard guards, a tiny shell waits on a pipe owned by the app
/// and becomes this executable's cleanup mode when the pipe closes. The kernel
/// closes it after a crash or SIGKILL too.
final class MenuBarAppGuard {
    static let cleanupArgument = "--menu-bar-cleanup"

    private let process = Process()
    private let input: FileHandle

    var isWaiting: Bool { process.isRunning }

    init?(executable: URL? = Bundle.main.executableURL) {
        guard let executable else { return nil }
        let pipe = Pipe()
        input = pipe.fileHandleForWriting
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = ["-c", "IFS= read -r _; exec \"$1\" \"$2\" \"$3\"", "sh", executable.path,
                             Self.cleanupArgument, String(ProcessInfo.processInfo.processIdentifier)]
        process.standardInput = pipe
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        do { try process.run() } catch { return nil }
    }

    /// A running `Process` keeps itself and its pipe alive.
    deinit { try? input.close() }

    /// The app that started the guard, or nil when this is not its cleanup.
    static func parent(in arguments: [String]) -> pid_t? {
        guard let index = arguments.firstIndex(of: cleanupArgument), arguments.indices.contains(index + 1)
        else { return nil }
        return pid_t(arguments[index + 1])
    }
}
