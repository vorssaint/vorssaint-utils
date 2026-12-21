// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Darwin
import Foundation

enum AgentInteractionTests {
    private static func object(_ data: Data?) -> [String: Any] {
        guard let data else { return [:] }
        return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
    }

    static func run(_ suite: TestSuite) {
        sessionHideDelay(suite)
        sessionEvents(suite)
        configuration(suite)
        providerSetup(suite)
        transport(suite)
    }

    private static func sessionHideDelay(_ suite: TestSuite) {
        let name = "AgentSessionHideDelay." + UUID().uuidString
        let defaults = UserDefaults(suiteName: name)!
        defer { defaults.removePersistentDomain(forName: name) }
        let key = DefaultsKey.notchAgentHideFinishedAfterHours
        suite.expect(AgentSessionHideDelay.saved(in: defaults) == .oneDay && Defaults.registeredDefaults[key] as? Int == 24,
                     "new and upgraded installations hide finished sessions after 24 hours")
        for value in [-1, 25, Int.max] {
            defaults.set(value, forKey: key)
            suite.expect(AgentSessionHideDelay.saved(in: defaults) == .oneDay, "unsupported delays fall back to 24 hours")
        }
        for delay in AgentSessionHideDelay.allCases {
            defaults.set(delay.rawValue, forKey: key)
            let payload = SettingsBackupSupport.payload(appVersion: "test") { $0 == key ? defaults.object(forKey: key) : nil }
            suite.expect(AgentSessionHideDelay.saved(in: defaults) == delay &&
                         SettingsBackupSupport.sanitizedSettings(from: payload)?[key] as? Int == delay.rawValue,
                         "the selected delay survives storage and backup, including Never")
        }
        for language in AppLanguage.allCases {
            let titles = Set(AgentSessionHideDelay.allCases.map { $0.title(in: language) })
            suite.expect(!titles.contains("") && titles.count == AgentSessionHideDelay.allCases.count &&
                         !FeatureStrings.agentSessions(language).hideFinishedAfter.isEmpty,
                         "each delay has a distinct label in \(language)")
        }
    }

    private static func packet(_ event: String, input: [String: Any] = [:], tool: String = "Bash",
                               extra: [String: Any] = [:]) -> Data {
        var body: [String: Any] = ["hook_event_name": event, "session_id": "session-1", "cwd": "/projects/demo",
                                   "tool_name": tool, "tool_input": input]
        body.merge(extra) { _, value in value }
        return try! JSONSerialization.data(withJSONObject: ["version": 1, "event": body,
            "origin": ["terminal": "Apple_Terminal", "tty": "/dev/ttys003"]])
    }

    private static func sessionEvents(_ suite: TestSuite) {
        suite.expect(AgentSessionEventDecoder.packet(packet("PermissionRequest"))?.state == .waiting,
                     "installed v1 hooks without a provider still report Claude sessions waiting for input")
        suite.expect(AgentSessionEventDecoder.packet(Data("{bad".utf8)) == nil
            && AgentSessionEventDecoder.packet(Data(repeating: 32, count: AgentInteractionProtocol.maximumBytes + 1)) == nil
            && AgentSessionEventDecoder.packet(packet("PermissionRequest", extra: ["session_id": ""])) == nil,
                     "invalid and oversized session events are ignored")
        suite.expect(!AgentPromptOrigin(terminal: "Apple_Terminal", tty: "/dev/tty", terminalSession: "").canFocus
            && !AgentPromptOrigin(terminal: "vscode", tty: "/dev/ttys003", terminalSession: "").canFocus
            && !AgentPromptOrigin(terminal: "Apple_Terminal", tty: "/dev/ttys003; rm -rf /", terminalSession: "").canFocus
            && AgentPromptOrigin(terminal: "iTerm.app", tty: "", terminalSession: UUID().uuidString).canFocus,
                     "only validated exact Terminal and iTerm session identities offer focus")
    }

    private static func configuration(_ suite: TestSuite) {
        let original: [String: Any] = ["model": "keep-me", "permissions": ["allow": ["Read"]], "hooks": [
            "PermissionRequest": [["matcher": "Bash", "hooks": [["type": "command", "command": "other-hook", "timeout": 4]]]],
            "FutureEvent": [["hooks": [["type": "command", "command": "future-hook"]]]]
        ]]
        do {
            let once = try AgentInteractionInstaller.updating(original, command: "our-hook", installed: true)
            let twice = try AgentInteractionInstaller.updating(once, command: "our-hook", installed: true)
            let removed = try AgentInteractionInstaller.updating(twice, command: "our-hook", installed: false)
            let encoded: ([String: Any]) throws -> Data = { try JSONSerialization.data(withJSONObject: $0, options: .sortedKeys) }
            suite.expect(try encoded(once) == encoded(twice), "installing hooks twice does not duplicate them")
            suite.expect(try encoded(original) == encoded(removed), "removal preserves every unrelated preference, event, matcher and hook")
            do {
                _ = try AgentInteractionInstaller.updating(["hooks": ["PermissionRequest": "invalid"]], command: "our-hook", installed: true)
                suite.expect(false, "malformed settings must not be replaced")
            } catch { suite.expect(true, "malformed settings remain untouched") }

            let home = temporary("install")
            defer { try? FileManager.default.removeItem(at: home) }
            try FileManager.default.createDirectory(at: home, withIntermediateDirectories: false)
            let helper = home.appendingPathComponent("helper")
            try Data("#!/bin/sh\nexit 0\n".utf8).write(to: helper)
            chmod(helper.path, 0o700)
            let installer = AgentInteractionInstaller(home: home, helper: helper)
            try installer.refreshInstalledHelper()
            suite.expect(!FileManager.default.fileExists(atPath: installer.installedHelper.path),
                         "starting the listener does not enroll an unconfigured user")
            try installer.writeSettings(original, expectedData: nil)
            let saved = try Data(contentsOf: installer.settings)
            try installer.install()
            suite.expect(installer.isInstalled, "explicit installation places the helper and all required hooks")
            let installedHooks = object(try Data(contentsOf: installer.settings))["hooks"] as? [String: Any]
            suite.expect(installedHooks?["SubagentStop"] != nil, "Claude retires child rows through SubagentStop")
            let settingsBeforeRefresh = try Data(contentsOf: installer.settings)
            let replacement = Data("#!/bin/sh\n# updated\nexit 0\n".utf8)
            try replacement.write(to: helper)
            try installer.refreshInstalledHelper()
            suite.expect(try Data(contentsOf: installer.installedHelper) == replacement
                         && Data(contentsOf: installer.settings) == settingsBeforeRefresh && installer.isInstalled,
                         "running Claude clients pick up the new helper at the same path without editing settings")
            try installer.uninstall()
            let uninstalled = try Data(contentsOf: installer.settings)
            suite.expect(!installer.isInstalled && object(uninstalled)["model"] as? String == "keep-me",
                         "uninstall removes only our hooks")
            let codex = AgentInteractionInstaller(home: home, helper: helper, provider: .codex)
            try codex.install()
            let codexSettings = object(try Data(contentsOf: codex.settings))
            let codexHooks = codexSettings["hooks"] as? [String: [[String: Any]]] ?? [:]
            func timeout(_ event: String) -> Int? {
                (codexHooks[event]?.first?["hooks"] as? [[String: Any]])?.first?["timeout"] as? Int
            }
            suite.expect(codex.isInstalled && codex.settings.lastPathComponent == "hooks.json"
                         && codex.command.contains("--provider codex") && timeout("PermissionRequest") == 3
                         && timeout("SessionEnd") == 3 && timeout("Interrupt") == 3,
                         "Codex uses independent configuration and bounded lifecycle hooks")
            try codex.uninstall()
            let claudeAfterCodexRemoval = try Data(contentsOf: installer.settings)
            suite.expect(!codex.isInstalled && object(claudeAfterCodexRemoval)["model"] as? String == "keep-me",
                         "removing Codex integration leaves Claude configuration intact")
            try Data("{\"model\":\"changed-elsewhere\"}".utf8).write(to: installer.settings)
            do {
                try installer.writeSettings(original, expectedData: saved)
                suite.expect(false, "a stale settings merge must fail")
            } catch {
                suite.expect(object(try Data(contentsOf: installer.settings))["model"] as? String == "changed-elsewhere",
                             "a concurrent Claude settings edit survives a rejected stale merge")
            }
            try FileManager.default.removeItem(at: installer.settings)
            let target = home.appendingPathComponent("linked-settings")
            try Data("{}".utf8).write(to: target)
            try FileManager.default.createSymbolicLink(at: installer.settings, withDestinationURL: target)
            do { try installer.install(); suite.expect(false, "symlinked settings require manual configuration") }
            catch { suite.expect(try Data(contentsOf: target) == Data("{}".utf8), "installation never replaces a settings symlink or its target") }
        } catch { suite.expect(false, "configuration test: \(error)") }
    }

    private static func providerSetup(_ suite: TestSuite) {
        let name = "com.vorssaint.tests.agent-session-setup." + UUID().uuidString
        let defaults = UserDefaults(suiteName: name)!
        defer { defaults.removePersistentDomain(forName: name) }
        let home = temporary("setup")
        defer { try? FileManager.default.removeItem(at: home) }
        let helper = home.appendingPathComponent("helper")
        let claude = AgentInteractionInstaller(home: home, helper: helper)
        let codex = AgentInteractionInstaller(home: home, helper: helper, provider: .codex)
        do {
            try FileManager.default.createDirectory(at: home, withIntermediateDirectories: false)
            let executable = Data("#!/bin/sh\nexit 0\n".utf8)
            try executable.write(to: helper)
            chmod(helper.path, 0o700)

            for other in AgentProvider.allCases where !other.supportsSessionSetup {
                try other.configureSessions(using: codex, in: defaults)
            }
            suite.expect(!codex.isInstalled && !claude.isInstalled
                         && Set(AgentProvider.allCases.filter(\.supportsSessionSetup)) == [.claude, .codex, .opencode],
                         "unsupported providers leave desktop and CLI setup alone")

            let plugin = home.appendingPathComponent("fixture-plugin.mjs")
            try Data("// fixture".utf8).write(to: plugin)
            let openCode = AgentOpenCodeInstaller(home: home, helper: helper, plugin: plugin)
            try AgentProvider.opencode.configureSessions(using: openCode, in: defaults)
            let installed = try FileManager.default.attributesOfItem(atPath: openCode.legacyPlugin.path)[.systemFileNumber] as? NSNumber
            try AgentProvider.opencode.configureSessions(using: openCode, in: defaults)
            let configured = try FileManager.default.attributesOfItem(atPath: openCode.legacyPlugin.path)[.systemFileNumber] as? NSNumber
            suite.expect(installed != nil && installed == configured && openCode.isInstalled && !codex.isInstalled && !claude.isInstalled
                         && !defaults.bool(forKey: DefaultsKey.notchAgentsClaudeDesktop)
                         && !defaults.bool(forKey: DefaultsKey.notchAgentSharedCodexSessions),
                         "OpenCode setup installs its plugin once without changing Claude or Codex setup")

            try AgentProvider.codex.configureSessions(using: codex, in: defaults)
            suite.expect(codex.isInstalled && !claude.isInstalled
                         && !defaults.bool(forKey: DefaultsKey.notchAgentsClaudeDesktop)
                         && !defaults.bool(forKey: DefaultsKey.notchAgentSharedCodexSessions),
                         "enabling Codex configures its CLI alongside automatic local desktop monitoring")
            try FileManager.default.removeItem(at: helper)
            try AgentProvider.codex.configureSessions(using: codex, in: defaults)
            suite.expect(codex.isInstalled, "re-enabling Codex keeps its existing hooks without copying the helper again")

            do {
                try AgentProvider.claude.configureSessions(using: claude, in: defaults)
                suite.expect(false, "missing Claude CLI setup must be reported")
            } catch {
                suite.expect(defaults.bool(forKey: DefaultsKey.notchAgentsClaudeDesktop) && !claude.isInstalled && codex.isInstalled,
                             "Claude Desktop remains enabled when its CLI setup fails, without disturbing Codex")
            }
            try executable.write(to: helper)
            chmod(helper.path, 0o700)
            try AgentProvider.claude.configureSessions(using: claude, in: defaults)
            suite.expect(claude.isInstalled && defaults.bool(forKey: DefaultsKey.notchAgentsClaudeDesktop),
                         "retrying a partial Claude setup installs the missing CLI hooks")

            defaults.set(false, forKey: DefaultsKey.notchAgentsClaudeDesktop)
            try FileManager.default.removeItem(at: helper)
            try AgentProvider.claude.configureSessions(using: claude, in: defaults)
            suite.expect(claude.isInstalled && defaults.bool(forKey: DefaultsKey.notchAgentsClaudeDesktop),
                         "an explicit setup also completes an existing CLI-only Claude configuration")
        } catch { suite.expect(false, "provider setup test: \(error)") }
    }

    private static func temporary(_ suffix: String) -> URL {
        // Keep AF_UNIX paths below its 104-byte limit even when TMPDIR is long.
        URL(fileURLWithPath: "/tmp/vorss-\(suffix)-\(UUID().uuidString.prefix(8))")
    }

    private static func client(_ path: URL) -> Int32 {
        let fd = Darwin.socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { return -1 }
        var timeout = timeval(tv_sec: 3, tv_usec: 0)
        _ = setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        address.sun_len = UInt8(MemoryLayout<sockaddr_un>.size)
        withUnsafeMutableBytes(of: &address.sun_path) { $0.copyBytes(from: Array(path.path.utf8) + [0]) }
        let result = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
        }
        if result != 0 { Darwin.close(fd); return -1 }
        return fd
    }

    private static func sendFrame(_ data: Data, fd: Int32) {
        let frame = data + Data([10])
        frame.withUnsafeBytes { bytes in
            var offset = 0
            while offset < bytes.count {
                let count = send(fd, bytes.baseAddress!.advanced(by: offset), min(1024, bytes.count - offset), 0)
                if count <= 0 { break }
                offset += count
            }
        }
    }

    private static func readFrame(_ fd: Int32) -> Data {
        var data = Data()
        var bytes = [UInt8](repeating: 0, count: 4096)
        while data.count < 300_000 {
            let count = recv(fd, &bytes, bytes.count, 0)
            if count <= 0 { return data }
            data.append(contentsOf: bytes.prefix(count))
            if data.last == 10 { return Data(data.dropLast()) }
        }
        return data
    }

    private static func transport(_ suite: TestSuite) {
        let directory = temporary("socket")
        defer { try? FileManager.default.removeItem(at: directory) }
        let server = AgentInteractionSocket(directory: directory)
        defer { server.stop() }
        let lock = NSLock()
        var received: Data?
        let arrived = DispatchSemaphore(value: 0)
        server.receive = { data in lock.withLock { received = data }; arrived.signal() }
        do {
            try server.start()
            let path = AgentInteractionPaths.socket(in: directory)
            var directoryInfo = stat(), socketInfo = stat()
            lstat(directory.path, &directoryInfo); lstat(path.path, &socketInfo)
            suite.expect(directoryInfo.st_mode & 0o777 == 0o700 && socketInfo.st_mode & 0o777 == 0o600,
                         "the local connection exposes no socket access to other users")
            let second = AgentInteractionSocket(directory: directory)
            do { try second.start(); suite.expect(false, "a second listener must not replace the first") }
            catch { suite.expect(true, "another app instance cannot steal the active socket") }

            let fd = client(path)
            guard fd >= 0 else { suite.expect(false, "same-user client connects"); return }
            defer { Darwin.close(fd) }
            let frame = packet("PermissionRequest")
            sendFrame(frame, fd: fd)
            suite.expect(arrived.wait(timeout: .now() + 2) == .success && lock.withLock { received == frame },
                         "the listener delivers the native session event")
            suite.expect(readFrame(fd) == AgentInteractionProtocol.fallback,
                         "legacy hooks immediately receive an empty reply and keep the permission decision in their client")
            var byte: UInt8 = 0
            suite.expect(recv(fd, &byte, 1, 0) == 0, "the connection closes after its one acknowledgement")

            let partialFD = client(path)
            guard partialFD >= 0 else { suite.expect(false, "partial-frame client connects"); return }
            defer { Darwin.close(partialFD) }
            _ = send(partialFD, "{", 1, 0)
            suite.expect(readFrame(partialFD) == AgentInteractionProtocol.fallback
                && arrived.wait(timeout: .now()) == .timedOut,
                "an incomplete frame times out without reporting a session")
            server.stop()
            suite.expect(!FileManager.default.fileExists(atPath: path.path), "stopping removes the listener socket")
        } catch { suite.expect(false, "socket test: \(error)") }

        let unsafe = temporary("unsafe")
        defer { try? FileManager.default.removeItem(at: unsafe) }
        do {
            try FileManager.default.createDirectory(at: unsafe, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o755])
            try AgentInteractionPaths.prepareDirectory(unsafe)
            suite.expect(false, "a publicly readable integration directory must be rejected")
        } catch { suite.expect(true, "unsafe integration directories are rejected") }
    }
}
