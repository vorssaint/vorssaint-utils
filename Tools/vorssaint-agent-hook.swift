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
        guard ["claude", "codex", "opencode", "copilot", "cursor"].contains(provider) else { return nil }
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
private func sessionProcess(_ event: [String: Any], provider: String) -> [String: Any]? {
    guard provider != "codex" else { return nil } // Shared daemon lifetime is not client lifetime.
    let requested = (event["process_id"] as? Int).flatMap { $0 > 0 && $0 <= Int(Int32.max) ? Int32($0) : nil }
    let names: [String: Set<String>] = ["claude": ["claude"], "cursor": ["agent", "cursor-agent"],
                                      "opencode": ["opencode"], "copilot": ["copilot"]]
    var pid = getppid()
    for _ in 0..<32 {
        guard pid > 1 else { return nil }
        var info = proc_bsdinfo()
        guard proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, Int32(MemoryLayout<proc_bsdinfo>.size)) == MemoryLayout<proc_bsdinfo>.size,
              info.pbi_uid == getuid() else { return nil }
        var bytes = [CChar](repeating: 0, count: 4 * Int(MAXPATHLEN))
        let length = proc_pidpath(pid, &bytes, UInt32(bytes.count))
        let name = length > 0 ? URL(fileURLWithPath: String(cString: bytes)).lastPathComponent : ""
        if requested == pid || (requested == nil && names[provider]?.contains(name) == true) {
            let started = Double(info.pbi_start_tvsec) + Double(info.pbi_start_tvusec) / 1_000_000
            return started > 0 ? ["pid": Int(pid), "started_at": started] : nil
        }
        guard info.pbi_ppid != UInt32(pid) else { return nil }
        pid = Int32(clamping: info.pbi_ppid)
    }
    return nil
}

private func exchange() -> Data? {
    guard let options else { return nil }
    let path = options.socket
    var directory = stat(), endpoint = stat()
    guard lstat(URL(fileURLWithPath: path).deletingLastPathComponent().path, &directory) == 0,
          directory.st_uid == getuid(), directory.st_mode & S_IFMT == S_IFDIR, directory.st_mode & 0o077 == 0,
          lstat(path, &endpoint) == 0, endpoint.st_uid == getuid(), endpoint.st_mode & S_IFMT == S_IFSOCK,
          endpoint.st_mode & 0o077 == 0 else { return nil }
    var input = Data()
    do {
        while let chunk = try FileHandle.standardInput.read(upToCount: min(8192, limit + 1 - input.count)), !chunk.isEmpty {
            input.append(chunk)
            if input.count > limit { return nil }
        }
    } catch { return nil }
    guard var event = (try? JSONSerialization.jsonObject(with: input)) as? [String: Any] else { return nil }
    if let name = options.event { event["hook_event_name"] = name }
    let process = sessionProcess(event, provider: options.provider)
    // Some installed plugins still send their original interaction payload.
    // Only session metadata crosses the socket, even with those older callers.
    if let id = (event["properties"] as? [String: Any])?["sessionID"] { event["session_id"] = id }
    event = event.filter { ["hook_event_name", "type", "session_id", "conversation_id", "agent_id", "cwd",
                            "workspace_roots", "tool_name", "notification_type", "title", "detail", "status"].contains($0.key) }
    let environment = ProcessInfo.processInfo.environment
    var tty = ttyname(STDERR_FILENO).map { String(cString: $0) } ?? ""
    if tty.isEmpty {
        // Hook stdio is normally piped. /dev/tty itself is not a stable tab
        // identity; ask the kernel for this process's controlling terminal.
        var info = proc_bsdinfo()
        if proc_pidinfo(getpid(), PROC_PIDTBSDINFO, 0, &info, Int32(MemoryLayout<proc_bsdinfo>.size)) == MemoryLayout<proc_bsdinfo>.size,
           info.e_tdev != UInt32.max, let name = devname(dev_t(bitPattern: info.e_tdev), S_IFCHR) {
            tty = "/dev/" + String(cString: name)
        }
    }
    let session = (environment["ITERM_SESSION_ID"] ?? environment["TERM_SESSION_ID"] ?? "")
        .split(separator: ":").last.map(String.init) ?? ""
    // A shared Codex daemon inherits its starter's terminal environment, not
    // necessarily the client requesting approval. Require a controlling tty
    // before trusting that environment as a return-to-terminal destination.
    let trustedOrigin = options.provider != "codex" || tty.hasPrefix("/dev/ttys")
    var packet: [String: Any] = ["version": 1, "provider": options.provider, "event": event, "origin": [
        "terminal": trustedOrigin ? (environment["TERM_PROGRAM"] ?? "") : "", "tty": tty,
        "terminal_session": trustedOrigin ? session : ""
    ]]
    if let process { packet["process"] = process }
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
