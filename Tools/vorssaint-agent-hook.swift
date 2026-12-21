// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

// Standalone native agent hook. Build with swiftc; no interpreter, networking
// dependency, prompt files, terminal injection, or diagnostic output required.
import Darwin
import Foundation

private let limit = 128 * 1024

private struct Options {
    let socket: String
    let provider: String
    let event: String?

    init?(_ arguments: [String]) {
        guard arguments.count >= 3, arguments.count % 2 == 1 else { return nil }
        var values: [String: String] = [:]
        for index in stride(from: 1, to: arguments.count, by: 2) {
            let key = arguments[index]
            guard ["--socket", "--provider", "--event"].contains(key), values[key] == nil else { return nil }
            values[key] = arguments[index + 1]
        }
        guard let socket = values["--socket"], !socket.isEmpty else { return nil }
        let provider = values["--provider"] ?? "claude"
        // The receiving app owns the provider registry.
        guard (1...64).contains(provider.utf8.count),
              provider.utf8.allSatisfy({ (97...122).contains($0) || (48...57).contains($0) || $0 == 45 || $0 == 95 })
        else { return nil }
        self.socket = socket; self.provider = provider; event = values["--event"]
    }
}

private let options = Options(CommandLine.arguments)

// The optional ACP client owns its permission UI. Skip only our duplicate
// ordinary Cursor hook; Cursor's native policy and other hooks still apply.
if options?.provider == "cursor", ProcessInfo.processInfo.environment["VORSSAINT_CURSOR_ACP"] == "1",
   let event = options?.event, event != "SessionMonitor", !event.hasPrefix("acp.") { exit(1) }

/// Verify the caller in our own ancestor chain. An ephemeral hook PID or a
/// reused PID cannot stand in for the lifetime of a session's owning process.
private func sessionProcess(_ event: [String: Any], provider: String) -> proc_bsdinfo? {
    guard provider != "codex" else { return nil } // Shared daemon lifetime is not client lifetime.
    let requested = (event["process_id"] as? Int).flatMap { $0 > 0 && $0 <= Int(Int32.max) ? Int32($0) : nil }
    // Only the OpenCode TUI plugin supplies its PID. Its V1 server can be
    // shared by remote clients even when the server itself runs in a terminal.
    if provider == "opencode", requested == nil { return nil }
    let names: [String: Set<String>] = ["claude": ["claude"], "cursor": ["agent", "cursor-agent"], "copilot": ["copilot"]]
    var pid = getppid()
    for _ in 0..<32 {
        guard pid > 1 else { return nil }
        var info = proc_bsdinfo()
        guard proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, Int32(MemoryLayout<proc_bsdinfo>.size)) == MemoryLayout<proc_bsdinfo>.size,
              info.pbi_uid == getuid() else { return nil }
        var bytes = [CChar](repeating: 0, count: 4 * Int(MAXPATHLEN))
        let length = proc_pidpath(pid, &bytes, UInt32(bytes.count))
        let binary = length > 0 ? URL(fileURLWithPath: String(cString: bytes)) : nil
        let name = binary?.lastPathComponent ?? ""
        // The native Claude installation's executable is named for its version.
        let versionedClaude = provider == "claude" && binary?.deletingLastPathComponent().path.hasSuffix("/claude/versions") == true
            && name.range(of: #"^[0-9]+\.[0-9]+\.[0-9]+$"#, options: .regularExpression) != nil
        if requested == pid || (requested == nil && (names[provider]?.contains(name) == true || versionedClaude)) {
            return info.pbi_start_tvsec > 0 ? info : nil
        }
        guard info.pbi_ppid != UInt32(pid) else { return nil }
        pid = Int32(clamping: info.pbi_ppid)
    }
    return nil
}

private func controllingTTY(_ info: proc_bsdinfo) -> String? {
    guard info.pbi_flags & UInt32(PROC_FLAG_CONTROLT) != 0, info.e_tdev != UInt32.max,
          let device = devname(dev_t(bitPattern: info.e_tdev), S_IFCHR) else { return nil }
    let name = String(cString: device)
    let suffix = name.dropFirst(4)
    guard name.hasPrefix("ttys"), (1...9).contains(suffix.utf8.count),
          suffix.utf8.allSatisfy({ (48...57).contains($0) }) else { return nil }
    return "/dev/" + name
}

/// A v1 server can be started by a shell as well as by the Desktop client.
/// Only the bundled sidecar launched by its own app establishes Desktop provenance.
private func isOpenCodeDesktopSidecar() -> Bool {
    func executable(_ pid: pid_t) -> URL? {
        var buffer = [CChar](repeating: 0, count: 4 * Int(MAXPATHLEN))
        guard proc_pidpath(pid, &buffer, UInt32(buffer.count)) > 0 else { return nil }
        return URL(fileURLWithPath: String(cString: buffer))
    }
    let pid = getppid()
    var info = proc_bsdinfo()
    guard let sidecar = executable(pid), sidecar.lastPathComponent == "opencode-cli",
          proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, Int32(MemoryLayout<proc_bsdinfo>.size)) == MemoryLayout<proc_bsdinfo>.size,
          info.pbi_uid == getuid(), let parent = executable(Int32(clamping: info.pbi_ppid)) else { return false }
    let directory = sidecar.deletingLastPathComponent()
    let contents = directory.deletingLastPathComponent()
    guard directory.lastPathComponent == "MacOS", contents.lastPathComponent == "Contents",
          let app = Bundle(url: contents.deletingLastPathComponent()),
          app.bundleIdentifier == "ai.opencode.desktop", let appExecutable = app.executableURL else { return false }
    return parent.standardizedFileURL == appExecutable.standardizedFileURL
}

private func terminalOrigin(provider: String, process: proc_bsdinfo?) -> [String: String] {
    var hook = proc_bsdinfo()
    let size = Int32(MemoryLayout<proc_bsdinfo>.size)
    let hookTTY = proc_pidinfo(getpid(), PROC_PIDTBSDINFO, 0, &hook, size) == size ? controllingTTY(hook) : nil
    // Piped stdio does not affect the controlling terminal. Some clients also
    // launch the hook in a new session; their verified process still owns its TTY.
    let ownerTTY = process.flatMap(controllingTTY)
    guard (provider != "opencode" || process != nil), let tty = ownerTTY ?? hookTTY,
          hookTTY == nil || hookTTY == tty else {
        return ["terminal": "", "tty": "", "terminal_session": ""]
    }
    let environment = ProcessInfo.processInfo.environment
    let session = [environment["ITERM_SESSION_ID"], environment["TERM_SESSION_ID"]]
        .compactMap { $0?.split(separator: ":").last.map(String.init) }
        .first { UUID(uuidString: $0) != nil } ?? ""
    return ["terminal": environment["TERM_PROGRAM"] ?? "", "tty": tty, "terminal_session": session]
}

private func exchange() -> Data? {
    guard let options else { return nil }
    let path = options.socket
    var directory = stat(), endpoint = stat()
    guard lstat(URL(fileURLWithPath: path).deletingLastPathComponent().path, &directory) == 0,
          directory.st_uid == getuid(), directory.st_mode & S_IFMT == S_IFDIR, directory.st_mode & 0o077 == 0,
          lstat(path, &endpoint) == 0, endpoint.st_uid == getuid(), endpoint.st_mode & S_IFMT == S_IFSOCK,
          endpoint.st_mode & 0o077 == 0 else { return nil }
    // A Claude Stop can include the entire final answer before the task
    // metadata. Keep the larger read local and the socket frame bounded.
    let inputLimit = options.provider == "claude" ? 2 * 1024 * 1024 : limit
    var input = Data()
    do {
        while let chunk = try FileHandle.standardInput.read(upToCount: min(8192, inputLimit + 1 - input.count)), !chunk.isEmpty {
            input.append(chunk)
            if input.count > inputLimit { return nil }
        }
    } catch { return nil }
    guard var event = (try? JSONSerialization.jsonObject(with: input)) as? [String: Any] else { return nil }
    if let name = options.event { event["hook_event_name"] = name }
    let claudeStop = options.provider == "claude" && event["hook_event_name"] as? String == "Stop"
    guard input.count <= limit || claudeStop else { return nil }
    // Claude also emits Stop between automatic updates from a monitor.
    // Never forward task descriptions, commands or scheduled prompts.
    let pendingWork = claudeStop && ["background_tasks", "session_crons"].contains {
        (event[$0] as? [Any])?.isEmpty == false
    }
    let process = sessionProcess(event, provider: options.provider)
    let desktop = options.provider == "opencode" && event["hook_event_name"] as? String == "SessionMonitor"
        && event["process_id"] == nil && event["source_app"] as? String == "ai.opencode.desktop" && isOpenCodeDesktopSidecar()
    // Some installed plugins still send their original interaction payload.
    // Only session metadata crosses the socket, even with those older callers.
    if let id = (event["properties"] as? [String: Any])?["sessionID"] { event["session_id"] = id }
    let openCodeMonitor = options.provider == "opencode" && event["hook_event_name"] as? String == "SessionMonitor"
    let child = openCodeMonitor && event["is_subagent"] as? Bool == true
    let permissionOnly = openCodeMonitor && event["status"] as? String == "waiting" && event["permission_only"] as? Bool == true
    event = event.filter { ["hook_event_name", "type", "session_id", "conversation_id", "agent_id", "cwd",
                            "workspace_roots", "tool_name", "notification_type", "title", "detail", "status"].contains($0.key) }
    if child { event["is_subagent"] = true }
    if pendingWork { event["has_pending_work"] = true }
    if permissionOnly { event["permission_only"] = true }
    if desktop { event["source_app"] = "ai.opencode.desktop" }
    var packet: [String: Any] = ["version": 1, "provider": options.provider, "event": event,
                                 "origin": terminalOrigin(provider: options.provider, process: process)]
    if let process {
        packet["process"] = ["pid": Int(process.pbi_pid),
                             "started_at": Double(process.pbi_start_tvsec) + Double(process.pbi_start_tvusec) / 1_000_000]
    }
    guard let encoded = try? JSONSerialization.data(withJSONObject: packet), encoded.count <= limit else { return nil }
    let fd = Darwin.socket(AF_UNIX, SOCK_STREAM, 0)
    guard fd >= 0 else { return nil }
    defer { Darwin.close(fd) }
    var noSignal: Int32 = 1
    _ = setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &noSignal, socklen_t(MemoryLayout<Int32>.size))
    var writeTimeout = timeval(tv_sec: 2, tv_usec: 0)
    _ = setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &writeTimeout, socklen_t(MemoryLayout<timeval>.size))
    var address = sockaddr_un()
    address.sun_family = sa_family_t(AF_UNIX)
    address.sun_len = UInt8(MemoryLayout<sockaddr_un>.size)
    let pathBytes = Array(path.utf8) + [0]
    guard pathBytes.count <= MemoryLayout.size(ofValue: address.sun_path) else { return nil }
    withUnsafeMutableBytes(of: &address.sun_path) { $0.copyBytes(from: pathBytes) }
    let connected = withUnsafePointer(to: &address) {
        $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
    }
    var uid = uid_t(), gid = gid_t()
    guard connected == 0, getpeereid(fd, &uid, &gid) == 0, uid == getuid() else { return nil }
    let outgoing = encoded + Data([10])
    let sendStarted = ProcessInfo.processInfo.systemUptime
    let sent = outgoing.withUnsafeBytes { bytes -> Bool in
        var offset = 0
        while offset < bytes.count {
            guard ProcessInfo.processInfo.systemUptime - sendStarted < 2 else { return false }
            let count = send(fd, bytes.baseAddress!.advanced(by: offset), min(1024, bytes.count - offset), 0)
            if count < 0 && errno == EINTR { continue }
            guard count > 0 else { return false }
            offset += count
        }
        return true
    }
    return sent ? Data() : nil
}

// Events are fire-and-forget. The hook never interprets a server decision.
_ = exchange()
if options?.provider == "cursor", options?.event == "preToolUse" {
    // This event has a permission response schema. Exit without a decision.
    exit(1)
}
FileHandle.standardOutput.write(Data("{}\n".utf8))
