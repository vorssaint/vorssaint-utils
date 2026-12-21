// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Darwin
import Foundation
import Security

enum AgentSessionProcess {
    /// Hidden Code tabs and their children may have no visible window binding.
    static func isClaudeDesktopCode(_ identity: AgentSessionProcessIdentity) -> Bool {
        guard case .running = status(identity), let path = executable(identity.pid) else { return false }
        let root = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/Claude").path
        return path.hasPrefix(root + "/claude-code") && path.hasSuffix("/claude.app/Contents/MacOS/claude")
    }

    static func status(_ identity: AgentSessionProcessIdentity) -> AgentSessionProcessStatus {
        guard identity.isValid else { return .unknown }
        var info = proc_bsdinfo()
        guard proc_pidinfo(identity.pid, PROC_PIDTBSDINFO, 0, &info, Int32(MemoryLayout<proc_bsdinfo>.size)) == MemoryLayout<proc_bsdinfo>.size else {
            return kill(identity.pid, 0) != 0 && errno == ESRCH ? .ended : .unknown
        }
        guard info.pbi_uid == getuid(), info.pbi_status != SZOMB else { return .ended }
        let started = Double(info.pbi_start_tvsec) + Double(info.pbi_start_tvusec) / 1_000_000
        return abs(started - identity.startedAt) < 0.000_002 ? .running : .ended
    }

    /// Follow only the registration's process and parents. The system login
    /// helper runs as root with the user's real UID, so use KERN_PROC_PID
    /// (which exposes its parent) even when proc_pidinfo disallows that helper.
    static func claudeTerminal(pid: Int32, version: String?) -> (AgentSessionProcessIdentity, AgentPromptOrigin)? {
        terminal(pid: pid) { path in
            let binary = URL(fileURLWithPath: path)
            return binary.lastPathComponent == "claude" || (binary.lastPathComponent == version &&
                binary.deletingLastPathComponent().path.hasSuffix("/claude/versions"))
        }
    }

    /// Resolve only the advertised listener. Run off the main thread and resolve
    /// again before focusing, since both a TCP port and a PID can be reused.
    static func codexTerminal(listeningPort: UInt16) -> (process: AgentSessionProcessIdentity, origin: AgentPromptOrigin)? {
        guard listeningPort != 0 else { return nil }
        let limit = 4096
        let result = BoundedProcessRunner.run("/usr/sbin/lsof",
            ["-nP", "-a", "-i4TCP@127.0.0.1:\(listeningPort)", "-sTCP:LISTEN", "-Fpf"],
            timeout: 1, maxOutputBytes: limit)
        guard !result.timedOut, result.status == 0, result.output.count < limit,
              let owner = listenerOwner(result.output),
              let match = terminal(pid: owner.pid, matching: { path in
                  URL(fileURLWithPath: path).lastPathComponent == "codex" && signedCodex(pid: owner.pid)
              }), owner.descriptors.contains(where: { fd in
                  var info = socket_fdinfo()
                  let size = Int32(MemoryLayout<socket_fdinfo>.size)
                  return proc_pidfdinfo(owner.pid, fd, PROC_PIDFDSOCKETINFO, &info, size) == size
                      && isLoopbackListener(info.psi, port: listeningPort)
              }), status(match.0) == .running else { return nil }
        return match
    }

    /// lsof prints one PID followed by its descriptor numbers. A second owner
    /// (e.g. SO_REUSEPORT) or any diagnostic makes the destination ambiguous.
    static func listenerOwner(_ data: Data) -> (pid: Int32, descriptors: [Int32])? {
        guard let fields = String(data: data, encoding: .utf8)?.split(separator: "\n"),
              let first = fields.first, first.first == "p", let pid = Int32(first.dropFirst()), pid > 1,
              fields.count > 1 else { return nil }
        var descriptors: [Int32] = []
        for field in fields.dropFirst() {
            guard field.first == "f", let fd = Int32(field.dropFirst()), fd >= 0 else { return nil }
            descriptors.append(fd)
        }
        return (pid, descriptors)
    }

    static func isLoopbackListener(_ socket: socket_info, port: UInt16) -> Bool {
        guard port != 0, socket.soi_family == AF_INET, socket.soi_type == SOCK_STREAM,
              socket.soi_protocol == IPPROTO_TCP, socket.soi_kind == SOCKINFO_TCP else { return false }
        let tcp = socket.soi_proto.pri_tcp
        return tcp.tcpsi_state == TSI_S_LISTEN
            && tcp.tcpsi_ini.insi_lport == Int32(port.bigEndian)
            && UInt32(bigEndian: tcp.tcpsi_ini.insi_laddr.ina_46.i46a_addr4.s_addr) == INADDR_LOOPBACK
    }

    private static let codexRequirement: SecRequirement? = {
        let rule = "identifier codex and anchor apple generic and certificate leaf[subject.OU] = \"2DC432GLL2\""
        var requirement: SecRequirement?
        guard SecRequirementCreateWithString(rule as CFString, [], &requirement) == errSecSuccess else { return nil }
        return requirement
    }()

    private static func signedCodex(pid: Int32) -> Bool {
        var code: SecCode?
        let attributes = [kSecGuestAttributePid as String: pid] as CFDictionary
        guard let codexRequirement, SecCodeCopyGuestWithAttributes(nil, attributes, [], &code) == errSecSuccess,
              let code else { return false }
        return SecCodeCheckValidity(code, [], codexRequirement) == errSecSuccess
    }

    private static func terminal(pid: Int32, matching executableMatches: (String) -> Bool)
        -> (AgentSessionProcessIdentity, AgentPromptOrigin)? {
        guard let owner = process(pid), owner.kp_eproc.e_ucred.cr_uid == getuid(),
              owner.kp_eproc.e_pcred.p_ruid == getuid(), owner.kp_proc.p_stat != SZOMB,
              let path = executable(pid), executableMatches(path) else { return nil }
        let device = owner.kp_eproc.e_tdev
        var bytes = [CChar](repeating: 0, count: Int(MAXPATHLEN))
        guard device != -1, devname_r(device, S_IFCHR, &bytes, Int32(bytes.count)) != nil else { return nil }
        let tty = "/dev/" + String(cString: bytes)
        guard AgentPromptOrigin.validTTY(tty) else { return nil }
        let start = owner.kp_proc.p_un.__p_starttime
        let identity = AgentSessionProcessIdentity(pid: pid, startedAt: Double(start.tv_sec) + Double(start.tv_usec) / 1_000_000)
        var parent = owner.kp_eproc.e_ppid
        for _ in 0..<32 {
            guard parent > 1, let info = process(parent), let path = executable(parent),
                  info.kp_eproc.e_pcred.p_ruid == getuid() else { return nil }
            let uid = info.kp_eproc.e_ucred.cr_uid
            guard uid == getuid() || (uid == 0 && path == "/usr/bin/login") else { return nil }
            if let terminal = terminalApplication(path) {
                guard status(identity) == .running else { return nil }
                return (identity, AgentPromptOrigin(terminal: terminal, tty: tty, terminalSession: "", verifiedRegistryTTY: true))
            }
            let name = URL(fileURLWithPath: path).lastPathComponent
            guard !["tmux", "screen", "ssh", "sshd", "sshd-session", "mosh-server"].contains(name),
                  info.kp_eproc.e_tdev == -1 || info.kp_eproc.e_tdev == device else { return nil }
            parent = info.kp_eproc.e_ppid
        }
        return nil
    }

    private static func process(_ pid: Int32) -> kinfo_proc? {
        var mib = [CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]
        var result = kinfo_proc(), count = MemoryLayout<kinfo_proc>.stride
        guard sysctl(&mib, UInt32(mib.count), &result, &count, nil, 0) == 0,
              count == MemoryLayout<kinfo_proc>.stride, result.kp_proc.p_pid == pid else { return nil }
        return result
    }

    private static func executable(_ pid: Int32) -> String? {
        var path = [CChar](repeating: 0, count: 4 * Int(MAXPATHLEN))
        guard proc_pidpath(pid, &path, UInt32(path.count)) > 0 else { return nil }
        return String(cString: path)
    }

    private static func terminalApplication(_ path: String) -> String? {
        if path == "/System/Applications/Utilities/Terminal.app/Contents/MacOS/Terminal" { return "Apple_Terminal" }
        guard path.hasSuffix("/Contents/MacOS/iTerm2") else { return nil }
        let app = URL(fileURLWithPath: path).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        return Bundle(url: app)?.bundleIdentifier == "com.googlecode.iterm2" ? "iTerm.app" : nil
    }
}
