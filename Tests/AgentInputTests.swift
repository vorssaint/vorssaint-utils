// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Combine
import Foundation

enum AgentInputContract {
    static func run(_ suite: TestSuite) {
        let session = "0f1e2d3c-4b5a-6978-8796-a5b4c3d2e1f0"
        let since = 1_794_612_600.0
        let call = "0123456789abcdef0123456789abcdef"
        func file(_ json: [String: Any]) -> Data {
            (try? JSONSerialization.data(withJSONObject: json)) ?? Data()
        }
        let question = file(["session_id": session, "reason": "question", "tool": "AskUserQuestion",
                             "cwd": "/Users/me/Projects/Vorssaint", "app": "com.anthropic.claudefordesktop",
                             "since": since])

        // Reading what the hook writes
        let parsed = AgentInputSupport.parse(question, fileName: "\(session).\(call).json")
        suite.expect(parsed?.session == session && parsed?.reason == .question
                        && parsed?.project == "Vorssaint" && parsed?.app == "com.anthropic.claudefordesktop"
                        && parsed?.since == Date(timeIntervalSince1970: since),
                     "a hook file becomes a waiting session with its reason, project, app and start")
        let permission = file(["reason": "permission", "tool": "Bash", "cwd": "", "app": "", "since": since])
        let permissionRequest = AgentInputSupport.parse(permission, fileName: "\(session).\(call).json")
        suite.expect(permissionRequest?.reason == .permission && permissionRequest?.app == nil
                        && permissionRequest?.project == "",
                     "a permission wait reads as one, and an empty app or folder is left out")
        suite.expect(AgentInputSupport.parse(question, fileName: "not-a-session.json") == nil
                        && AgentInputSupport.parse(question, fileName: "\(session).tmp") == nil
                        && AgentInputSupport.parse(Data("{".utf8), fileName: "\(session).\(call).json") == nil
                        && AgentInputSupport.parse(file(["reason": "lunch", "since": since]),
                                                   fileName: "\(session).\(call).json") == nil
                        && AgentInputSupport.parse(file(["reason": "question"]), fileName: "\(session).\(call).json") == nil,
                     "names that are not session ids, half-written files and unknown reasons are ignored")
        suite.expect(AgentInputSupport.session(ofFile: "\(session).\(call).json") == session
                        && AgentInputSupport.session(ofFile: "\(session).notice.json") == session
                        && AgentInputSupport.session(ofFile: "\(session).json") == nil
                        && AgentInputSupport.session(ofFile: "\(session).../x.json") == nil
                        && AgentInputSupport.session(ofFile: "\(session).ABC.json") == nil
                        && AgentInputSupport.session(ofFile: "\(session).\(call)-2.json") == session
                        && AgentInputSupport.session(ofFile: "\(session).\(call)-99.json") == session
                        && ["-1", "-100", "-02", "-x", "-"].allSatisfy {
                            AgentInputSupport.session(ofFile: "\(session).\(call)\($0).json") == nil
                        }
                        && AgentInputSupport.session(ofFile: ".\(session).\(call).tmp") == nil,
                     "a wait file is named after its session and one call")

        // Matching a live turn, ageing out and announcing
        suite.expect(AgentInputSupport.sessionID(forLog: "/Users/me/.claude/projects/x/\(session).jsonl") == session,
                     "a live turn is matched by its log's file name")
        let request = parsed!
        suite.expect(!AgentInputSupport.isStale(request, now: request.since.addingTimeInterval(3600))
                        && AgentInputSupport.isStale(request, now: request.since.addingTimeInterval(7 * 3600)),
                     "a wait left behind stops counting after six hours")
        let later = AgentInputRequest(session: session, reason: .permission, tool: "Bash", cwd: "",
                                      since: request.since.addingTimeInterval(90), app: nil)
        suite.expect(AgentInputSupport.arrivals([request], after: []) == [request]
                        && AgentInputSupport.arrivals([request], after: [request]).isEmpty
                        && AgentInputSupport.arrivals([later], after: [request]) == [later],
                     "only a new wait is announced, including a second one in the same session")

        // Reading a folder
        let folder = FileManager.default.temporaryDirectory
            .appending(path: "vorssaint-agent-input-\(UUID().uuidString)", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let old = "11111111-2222-3333-4444-555555555555"
        try? question.write(to: folder.appending(path: "\(session).\(call).json"))
        try? file(["reason": "question", "since": since - 8 * 3600]).write(to: folder.appending(path: "\(old).\(call).json"))
        try? Data("{}".utf8).write(to: folder.appending(path: ".\(session).tmp"))
        let read = AgentInputSupport.read(folder: folder, now: Date(timeIntervalSince1970: since + 60))
        suite.expect(read.requests.map(\.session) == [session]
                        && read.stale.map(\.lastPathComponent) == ["\(old).\(call).json"],
                     "a folder read keeps current waits and hands back stale files to remove")
        let big = "22222222-3333-4444-5555-666666666666"
        let linked = "33333333-4444-5555-6666-777777777777"
        var oversized = question
        oversized.append(Data(repeating: 0x20, count: AgentInputSupport.maxFileSize))
        try? oversized.write(to: folder.appending(path: "\(big).\(call).json"))
        try? FileManager.default.createSymbolicLink(at: folder.appending(path: "\(linked).\(call).json"),
                                                    withDestinationURL: folder.appending(path: "\(session).\(call).json"))
        let guarded = AgentInputSupport.read(folder: folder, now: Date(timeIntervalSince1970: since + 60))
        suite.expect(guarded.requests.map(\.session) == [session]
                        && AgentInputSupport.boundedContents(of: folder.appending(path: "\(big).\(call).json")) == nil
                        && AgentInputSupport.boundedContents(of: folder.appending(path: "\(linked).\(call).json")) == nil,
                     "an oversized file or a link is never read as a wait")
        let pipe = folder.appending(path: "44444444-5555-6666-7777-888888888888.\(call).json")
        mkfifo(pipe.path, 0o600)
        let started = Date()
        let pipeRead = AgentInputSupport.boundedContents(of: pipe)
        suite.expect(pipeRead == nil && Date().timeIntervalSince(started) < 1,
                     "a pipe in the folder is never read and never blocks")
        try? FileManager.default.removeItem(at: pipe)

        // A stale wait whose name a fresh wait took since the read stays
        let reused = folder.appending(path: "\(old).\(call).json")
        try? file(["reason": "permission", "since": since - 8 * 3600]).write(to: reused)
        let staleNow = AgentInputSupport.read(folder: folder, now: Date(timeIntervalSince1970: since + 60)).stale
        try? file(["reason": "permission", "since": since + 30]).write(to: reused)
        AgentInputSupport.removeIfStale(reused, now: Date(timeIntervalSince1970: since + 60))
        let freshKept = FileManager.default.fileExists(atPath: reused.path)
        try? file(["reason": "permission", "since": since - 8 * 3600]).write(to: reused)
        AgentInputSupport.removeIfStale(reused, now: Date(timeIntervalSince1970: since + 60))
        suite.expect(staleNow.contains(reused) && freshKept && !FileManager.default.fileExists(atPath: reused.path),
                     "a stale wait is checked again before it goes, so a fresh one in its place stays")

        // A pipe where the folder should be never blocks watching
        let pipeFolder = folder.appending(path: "not-a-folder")
        mkfifo(pipeFolder.path, 0o600)
        let pipeMonitor = AgentInputMonitor(folder: { pipeFolder }, sessionsFolder: { pipeFolder }, refreshHook: {})
        let watchStarted = Date()
        pipeMonitor.start()
        let watchTook = Date().timeIntervalSince(watchStarted)
        let pipeWaits = pipeMonitor.requests.isEmpty
        pipeMonitor.stop()
        try? FileManager.default.removeItem(at: pipeFolder)
        suite.expect(watchTook < 1 && pipeWaits && !pipeMonitor.isRunning,
                     "a pipe in place of the folder is never watched and never blocks")
        let otherCall = "fedcba9876543210fedcba9876543210"
        try? file(["reason": "permission", "tool": "Bash", "since": since + 30])
            .write(to: folder.appending(path: "\(session).\(otherCall).json"))
        try? file(["reason": "permission", "since": since + 40])
            .write(to: folder.appending(path: "\(session).notice.json"))
        let several = AgentInputSupport.read(folder: folder, now: Date(timeIntervalSince1970: since + 60)).requests
        suite.expect(several.count == 1 && several.first?.reason == .question
                        && several.first?.since == Date(timeIntervalSince1970: since),
                     "a session with several calls waiting reads as one wait, its oldest")
        try? FileManager.default.removeItem(at: folder.appending(path: "\(session).\(call).json"))
        let rest = AgentInputSupport.read(folder: folder, now: Date(timeIntervalSince1970: since + 60)).requests
        suite.expect(rest.count == 1 && rest.first?.reason == .permission,
                     "the session keeps waiting while another of its calls is left")
        try? FileManager.default.removeItem(at: folder.appending(path: "\(session).\(otherCall).json"))
        try? FileManager.default.removeItem(at: folder.appending(path: "\(session).notice.json"))

        // Claude Code's own session records, with no hook
        let records = folder.deletingLastPathComponent()
            .appending(path: "vorssaint-agent-sessions-\(UUID().uuidString)", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: records, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: records) }
        let other = "1a2b3c4d-5e6f-4a5b-8c7d-9e0f1a2b3c4d"
        func record(_ pid: Int, _ json: [String: Any]) {
            try? file(["pid": pid, "cwd": "/Users/me/Projects/overvu", "entrypoint": "claude-desktop",
                       "statusUpdatedAt": (since + 10) * 1000].merging(json) { $1 })
                .write(to: records.appending(path: "\(pid).json"))
        }
        record(101, ["sessionId": session, "status": "waiting", "waitingFor": "input needed"])
        record(102, ["sessionId": other, "status": "busy"])
        record(103, ["sessionId": "not-a-session", "status": "waiting"])
        record(104, ["sessionId": other, "status": "waiting", "pidDomain": "linux"])
        record(105, ["sessionId": other, "status": "waiting"])
        try? Data("{".utf8).write(to: records.appending(path: "106.json"))
        try? file(["pid": 107, "sessionId": other, "status": "waiting", "statusUpdatedAt": since * 1000])
            .write(to: records.appending(path: "notes.json"))
        try? file(["pid": 999, "sessionId": other, "status": "waiting", "statusUpdatedAt": since * 1000])
            .write(to: records.appending(path: "109.json"))
        let early = Date(timeIntervalSince1970: since - 600)
        func startTimes(_ pids: Set<Int32>) -> (Int32) -> Date? { { pids.contains($0) ? early : nil } }
        let fromRecords = AgentInputSupport.statusWaits(folder: records, processStarted: startTimes([101]))
        suite.expect(fromRecords.count == 1 && fromRecords.first?.session == session
                        && fromRecords.first?.reason == .waiting && fromRecords.first?.project == "overvu"
                        && fromRecords.first?.app == AgentInputSupport.claudeAppBundleID
                        && fromRecords.first?.since == Date(timeIntervalSince1970: since + 10),
                     "a running session whose record says waiting waits, with no hook and no reason")
        let everyPid = AgentInputSupport.statusWaits(folder: records) { _ in early }
        suite.expect(Set(everyPid.map(\.session)) == [session, other],
                     "busy, foreign, malformed, misnamed and mismatched records never wait")
        suite.expect(AgentInputSupport.statusWaits(folder: records) { _ in nil }.isEmpty,
                     "a record whose process is gone never waits")
        suite.expect(AgentInputSupport.statusWaits(folder: records) {
                        $0 == 101 ? Date(timeIntervalSince1970: since + 3600) : nil }.isEmpty,
                     "a process started after its record said waiting only reuses a crashed one's number")
        record(101, ["sessionId": session, "status": "waiting", "statusUpdatedAt": (since - 9 * 3600 + 600) * 1000])
        let oldOpen = Date(timeIntervalSince1970: since - 9 * 3600)
        suite.expect(AgentInputSupport.statusWaits(folder: records) { $0 == 101 ? oldOpen : nil }.count == 1,
                     "a live session still waits on a prompt opened hours ago")
        record(101, ["sessionId": session, "status": "waiting", "entrypoint": "cli"])
        suite.expect(AgentInputSupport.statusWaits(folder: records, processStarted: startTimes([101])).first?.app == nil,
                     "a session outside the Claude app names no app")
        try? Data(count: AgentInputSupport.maxRecordSize + 1).write(to: records.appending(path: "108.json"))
        suite.expect(AgentInputSupport.statusWaits(folder: records, processStarted: startTimes([108])).isEmpty,
                     "an oversized record is never read")
        let missingRecords = records.appending(path: "missing", directoryHint: .isDirectory)
        suite.expect(AgentInputSupport.statusWaits(folder: missingRecords).isEmpty,
                     "no sessions folder means no waits")
        let ownStart = AgentInputSupport.processStart(getpid())
        suite.expect(ownStart.map { $0 <= Date() && $0 > Date().addingTimeInterval(-86_400) } == true
                        && AgentInputSupport.processStart(-1) == nil,
                     "a running process has a start time, and a bad pid has none")

        let hookWait = AgentInputRequest(session: session, reason: .permission, tool: "Bash", cwd: "",
                                         since: Date(timeIntervalSince1970: since + 12), app: nil)
        let recordWait = AgentInputRequest(session: session, reason: .waiting, tool: nil, cwd: "",
                                           since: Date(timeIntervalSince1970: since + 10), app: nil)
        let otherWait = AgentInputRequest(session: other, reason: .waiting, tool: nil, cwd: "",
                                          since: Date(timeIntervalSince1970: since + 5), app: nil)
        let both = AgentInputSupport.merged(hook: [hookWait], status: [recordWait, otherWait])
        suite.expect(both.map(\.session) == [other, session] && both.last?.reason == .permission,
                     "the hook's reason wins for its session, and the record fills in the rest, oldest first")
        suite.expect(AgentInputSupport.arrivals([hookWait], after: [recordWait]).isEmpty
                        && AgentInputSupport.arrivals([recordWait], after: [hookWait]).isEmpty
                        && AgentInputSupport.arrivals([recordWait], after: []) == [recordWait]
                        && AgentInputSupport.arrivals([hookWait], after: [AgentInputRequest(
                            session: session, reason: .question, tool: nil, cwd: "",
                            since: Date(timeIntervalSince1970: since), app: nil)]) == [hookWait]
                        && AgentInputSupport.arrivals([recordWait], after: [AgentInputRequest(
                            session: session, reason: .waiting, tool: nil, cwd: "",
                            since: Date(timeIntervalSince1970: since), app: nil)]) == [recordWait],
                     "one wait seen by the record and then the hook is announced once, and a new one is news")
        let laterHookWait = AgentInputRequest(session: session, reason: .permission, tool: "Bash", cwd: "",
                                              since: Date(timeIntervalSince1970: since + 40), app: nil)
        suite.expect(AgentInputSupport.arrivals([laterHookWait], after: [recordWait]) == [laterHookWait]
                        && AgentInputSupport.arrivals([recordWait], after: [laterHookWait]) == [recordWait],
                     "a new wait that arrives as the source changes is still news")
        suite.expect(AgentInputSupport.parse(file(["reason": "waiting", "since": since]),
                                             fileName: "\(session).\(call).json") == nil,
                     "the hook never names the record's reason")
        suite.expect(FeatureStrings.agentInput(.enUS).reason(.waiting).isEmpty,
                     "a wait only the record saw names no reason")
        for name in (try? FileManager.default.contentsOfDirectory(atPath: records.path)) ?? [] {
            try? FileManager.default.removeItem(at: records.appending(path: name))
        }

        // Watching follows the folder of the selected profile
        let otherFolder = folder.deletingLastPathComponent()
            .appending(path: "vorssaint-agent-input-other-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: otherFolder) }
        var watched = folder
        var refreshed = false
        let monitor = AgentInputMonitor(folder: { watched }, sessionsFolder: { records }, refreshHook: { refreshed = true })
        func settle() { RunLoop.main.run(until: Date().addingTimeInterval(0.4)) }
        let fresh = file(["session_id": session, "reason": "question", "since": Date().timeIntervalSince1970])
        try? fresh.write(to: folder.appending(path: "\(session).\(call).json"))
        monitor.start()
        settle()
        let beforeSwitch = monitor.requests.map(\.session)
        watched = otherFolder
        monitor.use(folder: watched)
        let rightAfter = monitor.requests.isEmpty
        settle()
        suite.expect(beforeSwitch == [session] && rightAfter && monitor.requests.isEmpty
                        && monitor.isRunning && monitor.folder == otherFolder && refreshed,
                     "switching profiles drops the old profile's waits at once and watches the new folder")
        monitor.stop()

        // A record saying waiting shows through the monitor, with no hook
        let recordedMonitor = AgentInputMonitor(folder: { otherFolder }, sessionsFolder: { records }, refreshHook: {},
                                                retryInterval: 0.1)
        recordedMonitor.start()
        settle()
        let noRecordWaitYet = recordedMonitor.requests.isEmpty
        var announced: [String] = []
        let listening = recordedMonitor.arrived.sink { announced.append($0.session) }
        let ownPid = Int(getpid())
        try? file(["pid": ownPid, "sessionId": other, "status": "waiting", "cwd": "/tmp/overvu",
                   "statusUpdatedAt": Date().timeIntervalSince1970 * 1000])
            .write(to: records.appending(path: "\(ownPid).json.tmp"))
        try? FileManager.default.moveItem(at: records.appending(path: "\(ownPid).json.tmp"),
                                          to: records.appending(path: "\(ownPid).json"))
        settle()
        let shown = recordedMonitor.requests.map(\.session)
        try? FileManager.default.removeItem(at: records.appending(path: "\(ownPid).json"))
        settle()
        let recordGone = recordedMonitor.requests.isEmpty
        suite.expect(noRecordWaitYet && shown == [other] && announced == [other] && recordGone,
                     "a record that starts waiting shows and is announced, and goes when the record does")

        // The sessions folder made anew, as by a cleanup, is watched again
        try? FileManager.default.removeItem(at: records)
        settle()
        try? FileManager.default.createDirectory(at: records, withIntermediateDirectories: true)
        settle()
        try? file(["pid": ownPid, "sessionId": other, "status": "waiting", "cwd": "/tmp/overvu",
                   "statusUpdatedAt": Date().timeIntervalSince1970 * 1000])
            .write(to: records.appending(path: "\(ownPid).json.tmp"))
        try? FileManager.default.moveItem(at: records.appending(path: "\(ownPid).json.tmp"),
                                          to: records.appending(path: "\(ownPid).json"))
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))
        suite.expect(recordedMonitor.requests.map(\.session) == [other] && announced == [other, other],
                     "a sessions folder made anew is watched again at once")
        try? FileManager.default.removeItem(at: records.appending(path: "\(ownPid).json"))
        listening.cancel()
        recordedMonitor.stop()

        ClaudeHookSetupContract.run(suite)

        // The strip's words
        let strings = FeatureStrings.agentInput(.enUS)
        suite.expect(strings.waiting(count: 1) == "Needs you" && strings.waiting(count: 2) == "2 need you"
                        && strings.noticeTitle("Claude") == "Claude needs you"
                        && strings.reason(.permission) == "Permission",
                     "the strip and notice read Needs you, 2 need you and Claude needs you")
        for language in AppLanguage.allCases {
            let s = FeatureStrings.agentInput(language)
            let values = [s.needsYou, s.needYouFormat, s.noticeTitleFormat, s.question, s.permission, s.waitingFormat]
            suite.expect(values.allSatisfy { !$0.isEmpty }
                            && s.needYouFormat.contains("%d") && s.noticeTitleFormat.contains("%@")
                            && s.waitingFormat.contains("%@"),
                         "agent input strings are complete in \(language.rawValue)")
        }
    }
}

enum ClaudeHookSetupContract {
    static func run(_ suite: TestSuite) {
        let script = URL(fileURLWithPath: "/Users/me/.claude/vorssaint/needs-input-hook.sh")
        let theirs: [String: Any] = [
            "theme": "auto",
            "hooks": [
                "Stop": [["hooks": [["type": "command", "command": "'/opt/bartender/hook.sh' Idle"]]]],
                "PreToolUse": [["matcher": "Bash", "hooks": [["type": "command", "command": "lint"]]]],
            ],
        ]
        func same(_ a: [String: Any], _ b: [String: Any]) -> Bool { NSDictionary(dictionary: a).isEqual(to: b) }

        // Merging into the person's settings
        let added = ClaudeHookSetup.adding(to: theirs, script: script) ?? [:]
        let hooks = added["hooks"] as? [String: Any] ?? [:]
        suite.expect(ClaudeHookSetup.isConnected(added, script: script) && !ClaudeHookSetup.isConnected(theirs, script: script),
                     "setting up adds every needed hook")
        suite.expect((added["theme"] as? String) == "auto"
                        && (hooks["Stop"] as? [Any])?.count == 2 && (hooks["PreToolUse"] as? [Any])?.count == 2,
                     "the person's own settings and other apps' hooks stay beside Vorssaint's")
        suite.expect(same(ClaudeHookSetup.adding(to: added, script: script) ?? [:], added),
                     "setting up again adds nothing twice")
        suite.expect(same(ClaudeHookSetup.removing(from: added), theirs),
                     "removing gives the settings back exactly as they were")
        suite.expect(same(ClaudeHookSetup.removing(from: theirs), theirs) && same(ClaudeHookSetup.removing(from: [:]), [:]),
                     "removing leaves settings without Vorssaint's hooks alone")
        let oddHooks: [String: Any] = ["theme": "auto", "hooks": "managed elsewhere"]
        let oddEvent: [String: Any] = ["hooks": ["Stop": ["command": "'/opt/bartender/hook.sh' Idle"],
                                                 "PreToolUse": [["matcher": "Bash", "hooks": []]]]]
        suite.expect(ClaudeHookSetup.adding(to: oddHooks, script: script) == nil
                        && ClaudeHookSetup.adding(to: oddEvent, script: script) == nil
                        && same(ClaudeHookSetup.removing(from: oddHooks), oddHooks)
                        && same(ClaudeHookSetup.removing(from: oddEvent), oddEvent),
                     "settings in a shape this version does not know are never rewritten")
        let quoted = ClaudeHookSetup.command(script: URL(fileURLWithPath: "/Users/o'neil/hook.sh"), action: "set")
        suite.expect(quoted == "'/Users/o'\\''neil/hook.sh' set \(ClaudeHookSetup.marker)",
                     "a home folder with a quote in it stays one argument")

        // Files, in a home folder of its own
        let home = FileManager.default.temporaryDirectory
            .appending(path: "vorssaint-hook-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: home) }
        let standard = ClaudeAccountProfile()
        let settingsURL = ClaudeHookSetup.settingsURL(home: home, profile: standard)
        try? FileManager.default.createDirectory(at: settingsURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? JSONSerialization.data(withJSONObject: theirs).write(to: settingsURL)
        suite.expect(ClaudeHookSetup.status(home: home, profile: standard) == .notConnected, "a fresh Mac is not connected")
        let connected = (try? ClaudeHookSetup.connect(home: home, profile: standard)) != nil
        let scriptPath = ClaudeHookSetup.scriptURL(home: home, profile: standard).path
        suite.expect(connected && ClaudeHookSetup.status(home: home, profile: standard) == .connected
                        && FileManager.default.isExecutableFile(atPath: scriptPath)
                        && FileManager.default.fileExists(atPath: settingsURL.deletingLastPathComponent()
                            .appending(path: "settings.json.before-vorssaint").path),
                     "Set up writes the script, connects Claude Code and keeps a backup")

        // An older Vorssaint's script is brought up to date, settings untouched
        let settingsBefore = try? Data(contentsOf: settingsURL)
        try? "#!/bin/bash\n# older\n".write(toFile: scriptPath, atomically: true, encoding: .utf8)
        let olderStatus = ClaudeHookSetup.status(home: home, profile: standard)
        let refreshedScript = ClaudeHookSetup.refreshScript(home: home, profile: standard)
        suite.expect(olderStatus == .notConnected && refreshedScript
                        && (try? String(contentsOfFile: scriptPath, encoding: .utf8)) == ClaudeHookSetup.scriptSource
                        && FileManager.default.isExecutableFile(atPath: scriptPath)
                        && (try? Data(contentsOf: settingsURL)) == settingsBefore
                        && ClaudeHookSetup.status(home: home, profile: standard) == .connected
                        && !ClaudeHookSetup.refreshScript(home: home, profile: standard),
                     "an out-of-date script that the settings still run is rewritten, and settings.json is left alone")

        // The script itself, as Claude Code runs it
        func hook(_ action: String, _ json: String) {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: scriptPath)
            process.arguments = [action]
            var environment = ProcessInfo.processInfo.environment
            environment["HOME"] = home.path
            environment["__CFBundleIdentifier"] = "com.anthropic.claudefordesktop"
            process.environment = environment
            let input = Pipe()
            process.standardInput = input
            process.standardOutput = FileHandle.nullDevice
            process.standardError = FileHandle.nullDevice
            try? process.run()
            input.fileHandleForWriting.write(Data(json.utf8))
            try? input.fileHandleForWriting.close()
            process.waitUntilExit()
        }
        let session = "0f1e2d3c-4b5a-6978-8796-a5b4c3d2e1f0"
        let folder = AgentInputSupport.folder(home: home, profile: standard)
        hook("set", #"{"session_id":"\#(session)","hook_event_name":"PreToolUse","tool_name":"AskUserQuestion","cwd":"/Users/me/My \"app\""}"#)
        let written = AgentInputSupport.read(folder: folder, now: Date()).requests.first
        suite.expect(written?.session == session && written?.reason == .question
                        && written?.cwd == #"/Users/me/My "app""# && written?.app == "com.anthropic.claudefordesktop",
                     "the script records a question with its folder and app")
        hook("set", #"{"session_id":"\#(session)","hook_event_name":"Notification","message":"Claude is waiting for your input"}"#)
        hook("clear", #"{"session_id":"\#(session)"}"#)
        suite.expect(AgentInputSupport.read(folder: folder, now: Date()).requests.isEmpty,
                     "answering clears the wait")
        hook("set", #"{"session_id":"\#(session)","hook_event_name":"Notification","message":"Claude is waiting for your input"}"#)
        hook("set", #"{"session_id":"../../escape","hook_event_name":"PermissionRequest","tool_name":"Bash"}"#)
        suite.expect(AgentInputSupport.read(folder: folder, now: Date()).requests.isEmpty
                        && !FileManager.default.fileExists(atPath: home.appending(path: ".claude/escape.json").path),
                     "an idle reminder is not a wait, and a malformed session never becomes a path")
        hook("set", #"{"session_id":"\#(session)","hook_event_name":"PermissionRequest","tool_name":"Bash","cwd":""}"#)
        suite.expect(AgentInputSupport.read(folder: folder, now: Date()).requests.first?.reason == .permission,
                     "a permission prompt records a permission wait")

        // A tool finishing ends only its own wait
        func waiting() -> Bool { !AgentInputSupport.read(folder: folder, now: Date()).requests.isEmpty }
        hook("clear", #"{"session_id":"\#(session)"}"#)
        hook("set", #"{"session_id":"\#(session)","hook_event_name":"PreToolUse","tool_name":"AskUserQuestion","tool_use_id":"toolu_ask","tool_input":{"questions":[]}}"#)
        hook("done", #"{"session_id":"\#(session)","hook_event_name":"PostToolUse","tool_name":"Read","tool_use_id":"toolu_read","tool_input":{"file_path":"/tmp/a"}}"#)
        let afterUnrelated = waiting()
        hook("done", #"{"session_id":"\#(session)","hook_event_name":"PostToolUseFailure","tool_name":"AskUserQuestion","tool_use_id":"toolu_ask","tool_input":{"questions":[]}}"#)
        suite.expect(afterUnrelated && !waiting(),
                     "a question waits through another tool finishing first and ends when its own call does")
        hook("set", #"{"session_id":"\#(session)","hook_event_name":"PermissionRequest","tool_name":"Bash","tool_input":{"command":"rm -r build"}}"#)
        hook("done", #"{"session_id":"\#(session)","hook_event_name":"PostToolUse","tool_name":"Bash","tool_use_id":"toolu_other","tool_input":{"command":"ls"}}"#)
        hook("done", #"{"session_id":"\#(session)","hook_event_name":"PostToolUse","tool_name":"Grep","tool_use_id":"toolu_grep","tool_input":{"command":"rm -r build"}}"#)
        let afterOthers = waiting()
        hook("done", #"{"session_id":"\#(session)","hook_event_name":"PostToolUse","tool_name":"Bash","tool_use_id":"toolu_rm","tool_input":{"command":"rm -r build"}}"#)
        suite.expect(afterOthers && !waiting(),
                     "a permission waits through other calls, even of the same tool, and ends when the asked call finishes")
        hook("set", #"{"session_id":"\#(session)","hook_event_name":"PermissionRequest","tool_name":"Bash","tool_input":{"command":"make"}}"#)
        hook("clear", #"{"session_id":"\#(session)","hook_event_name":"Stop"}"#)
        suite.expect(!waiting(), "the turn ending clears any wait")
        hook("set", #"{"session_id":"\#(session)","hook_event_name":"Notification","notification_type":"permission_prompt","message":"Claude needs your permission"}"#)
        suite.expect(AgentInputSupport.read(folder: folder, now: Date()).requests.first?.reason == .permission,
                     "a permission notification alone still records a wait")
        hook("done", #"{"session_id":"\#(session)","hook_event_name":"PostToolUse","tool_name":"Read","tool_use_id":"toolu_read","tool_input":{"file_path":"/tmp/a"}}"#)
        hook("done", #"{"session_id":"\#(session)","hook_event_name":"PostToolUse","tool_name":"Bash","tool_input":{}}"#)
        suite.expect(waiting(), "a wait with no call to match survives tools finishing")
        hook("set", #"{"session_id":"\#(session)","hook_event_name":"PermissionRequest","tool_name":"Bash","tool_input":{"command":"ls"}}"#)
        hook("done", #"{"session_id":"\#(session)","hook_event_name":"PostToolUse","tool_name":"Bash","tool_use_id":"toolu_ls","tool_input":{"command":"ls"}}"#)
        let notice = folder.appending(path: "\(session).notice.json")
        suite.expect(FileManager.default.fileExists(atPath: notice.path) && waiting(),
                     "a wait with no call survives another call waiting and finishing")
        hook("clear", #"{"session_id":"\#(session)","hook_event_name":"UserPromptSubmit"}"#)
        suite.expect(!waiting(), "a new prompt ends a wait no call matched")

        // Two calls waiting at once stay apart, finished in either order
        let ask = #"{"session_id":"\#(session)","hook_event_name":"PreToolUse","tool_name":"AskUserQuestion","tool_use_id":"toolu_ask2","tool_input":{"questions":[]}}"#
        let askDone = ask.replacingOccurrences(of: "PreToolUse", with: "PostToolUse")
        let make = #"{"session_id":"\#(session)","hook_event_name":"PermissionRequest","tool_name":"Bash","tool_input":{"command":"make"}}"#
        let makeDone = #"{"session_id":"\#(session)","hook_event_name":"PostToolUse","tool_name":"Bash","tool_use_id":"toolu_make","tool_input":{"command":"make"}}"#
        for (first, second) in [(makeDone, askDone), (askDone, makeDone)] {
            hook("set", ask)
            hook("set", make)
            let both = (try? FileManager.default.contentsOfDirectory(atPath: folder.path))?
                .filter { $0.hasSuffix(".json") }.count == 2
            hook("done", first)
            let afterFirst = waiting()
            hook("done", second)
            suite.expect(both && afterFirst && !waiting(),
                         "two waiting calls keep their own files and the session waits until both finish")
        }

        // Identical permission requests each wait until their own call finishes
        hook("set", make)
        hook("set", make)
        let copies = (try? FileManager.default.contentsOfDirectory(atPath: folder.path))?
            .filter { $0.hasSuffix(".json") }.count == 2
        hook("done", makeDone)
        let afterOne = waiting()
        hook("done", makeDone)
        suite.expect(copies && afterOne && !waiting(),
                     "two identical requests keep two copies, and finishing one leaves the other waiting")
        var raced = true
        for _ in 0..<10 {
            hook("set", make)
            hook("set", make)
            let together = [Process(), Process()]
            for process in together {
                process.executableURL = URL(fileURLWithPath: scriptPath)
                process.arguments = ["done"]
                var environment = ProcessInfo.processInfo.environment
                environment["HOME"] = home.path
                process.environment = environment
                let input = Pipe()
                process.standardInput = input
                process.standardOutput = FileHandle.nullDevice
                process.standardError = FileHandle.nullDevice
                try? process.run()
                input.fileHandleForWriting.write(Data(makeDone.utf8))
                try? input.fileHandleForWriting.close()
            }
            together.forEach { $0.waitUntilExit() }
            if waiting() { raced = false; hook("clear", #"{"session_id":"\#(session)"}"#) }
        }
        suite.expect(raced, "two identical calls finishing together each end one copy")

        // A question's own permission prompt is the same wait
        hook("set", ask)
        hook("set", #"{"session_id":"\#(session)","hook_event_name":"PermissionRequest","tool_name":"AskUserQuestion","tool_input":{"questions":[]}}"#)
        let oneFile = (try? FileManager.default.contentsOfDirectory(atPath: folder.path))?
            .filter { $0.hasSuffix(".json") }.count == 1
        hook("done", askDone)
        suite.expect(oneFile && !waiting(), "a question's permission prompt adds no second wait, so answering ends it")

        hook("set", make)
        let disconnected = (try? ClaudeHookSetup.disconnect(home: home, profile: standard)) != nil
        let after = ClaudeHookSetup.readSettings(at: settingsURL) ?? [:]
        suite.expect(disconnected && ClaudeHookSetup.status(home: home, profile: standard) == .notConnected && same(after, theirs)
                        && !FileManager.default.fileExists(atPath: scriptPath)
                        && (try? FileManager.default.contentsOfDirectory(atPath: folder.path))?.isEmpty == true,
                     "Remove restores the settings, removes the script and empties the waits folder it keeps")
        try? FileManager.default.createDirectory(at: URL(fileURLWithPath: scriptPath).deletingLastPathComponent(),
                                                 withIntermediateDirectories: true)
        try? "# older\n".write(toFile: scriptPath, atomically: true, encoding: .utf8)
        suite.expect(!ClaudeHookSetup.refreshScript(home: home, profile: standard)
                        && (try? String(contentsOfFile: scriptPath, encoding: .utf8)) == "# older\n",
                     "a script the settings no longer run is never rewritten")
        var partial = theirs
        partial["hooks"] = ["PostToolUse": [["hooks": [["type": "command",
                                                        "command": ClaudeHookSetup.command(script: URL(fileURLWithPath: scriptPath), action: "clear")]]]]]
        try? JSONSerialization.data(withJSONObject: partial).write(to: settingsURL)
        suite.expect(!ClaudeHookSetup.refreshScript(home: home, profile: standard)
                        && (try? String(contentsOfFile: scriptPath, encoding: .utf8)) == "# older\n",
                     "a script run by an older set of entries waits for Set up instead of being rewritten")
        try? FileManager.default.removeItem(atPath: scriptPath)

        // A settings file linked from a dotfiles folder stays a link
        let dotfiles = home.appending(path: "dotfiles-settings.json")
        try? Data(#"{"model":"opus"}"#.utf8).write(to: dotfiles)
        try? FileManager.default.removeItem(at: settingsURL)
        try? FileManager.default.removeItem(at: settingsURL.deletingLastPathComponent().appending(path: "settings.json.before-vorssaint"))
        try? FileManager.default.createSymbolicLink(at: settingsURL, withDestinationURL: dotfiles)
        let linkedConnected = (try? ClaudeHookSetup.connect(home: home, profile: standard)) != nil
        let stillLink = (try? FileManager.default.destinationOfSymbolicLink(atPath: settingsURL.path)) == dotfiles.path
        let backupData = try? Data(contentsOf: settingsURL.deletingLastPathComponent().appending(path: "settings.json.before-vorssaint"))
        suite.expect(linkedConnected && stillLink
                        && ClaudeHookSetup.isConnected(ClaudeHookSetup.readSettings(at: dotfiles) ?? [:],
                                                       script: URL(fileURLWithPath: scriptPath))
                        && backupData == Data(#"{"model":"opus"}"#.utf8),
                     "Set up writes a linked settings file where it lives, keeps the link and backs up its contents")
        try? ClaudeHookSetup.disconnect(home: home, profile: standard)
        let missingTarget = home.appending(path: "dotfiles-new/settings.json")
        try? FileManager.default.removeItem(at: settingsURL)
        try? FileManager.default.createSymbolicLink(atPath: settingsURL.path, withDestinationPath: "../dotfiles-new/settings.json")
        let missingConnected = (try? ClaudeHookSetup.connect(home: home, profile: standard)) != nil
        suite.expect(missingConnected
                        && (try? FileManager.default.destinationOfSymbolicLink(atPath: settingsURL.path)) == "../dotfiles-new/settings.json"
                        && ClaudeHookSetup.isConnected(ClaudeHookSetup.readSettings(at: missingTarget) ?? [:],
                                                       script: URL(fileURLWithPath: scriptPath)),
                     "a link to a settings file not created yet stays a link, and the file is made where it points")
        try? ClaudeHookSetup.disconnect(home: home, profile: standard)
        try? FileManager.default.removeItem(at: settingsURL)
        try? JSONSerialization.data(withJSONObject: theirs).write(to: settingsURL)

        try? Data("{ not json".utf8).write(to: settingsURL)
        let refused = (try? ClaudeHookSetup.connect(home: home, profile: standard)) == nil
        suite.expect(refused && ClaudeHookSetup.status(home: home, profile: standard) == .unreadable
                        && (try? String(contentsOf: settingsURL, encoding: .utf8)) == "{ not json",
                     "a settings file that is not JSON is never changed")
        let odd = #"{"hooks":{"Stop":{"command":"elsewhere"}}}"#
        try? Data(odd.utf8).write(to: settingsURL)
        let refusedOdd = (try? ClaudeHookSetup.connect(home: home, profile: standard)) == nil
        suite.expect(refusedOdd && (try? String(contentsOf: settingsURL, encoding: .utf8)) == odd,
                     "Set up reports a failure and leaves a settings file in an unknown shape untouched")

        // Another Claude profile keeps its own hook and waits
        let work = home.appending(path: ".claude-work", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: work, withIntermediateDirectories: true,
                                                 attributes: [.posixPermissions: 0o700])
        try? Data("{}".utf8).write(to: work.appending(path: ".claude.json"))
        let profile = ClaudeAccountProfile(directory: work.path)
        try? Data("{}".utf8).write(to: settingsURL)
        let workConnected = (try? ClaudeHookSetup.connect(home: home, profile: profile)) != nil
        suite.expect(workConnected && ClaudeHookSetup.status(home: home, profile: profile) == .connected
                        && ClaudeHookSetup.status(home: home, profile: standard) == .notConnected
                        && ClaudeHookSetup.settingsURL(home: home, profile: profile).path == work.appending(path: "settings.json").path
                        && AgentInputSupport.folder(home: home, profile: profile).path
                            == work.appending(path: "vorssaint/needs-input").path
                        && ClaudeHookSetup.knownProfiles(home: home, selected: profile).map(\.directory) == ["", work.path],
                     "Set up installs in the selected profile only, its waits sit there, and uninstalling knows both")
        let workHook = ClaudeHookSetup.scriptURL(home: home, profile: profile)
        let process = Process()
        process.executableURL = workHook
        process.arguments = ["set"]
        let input = Pipe()
        process.standardInput = input
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try? process.run()
        input.fileHandleForWriting.write(Data(#"{"session_id":"\#(session)","hook_event_name":"PermissionRequest","tool_name":"Bash","tool_input":{"command":"ls"}}"#.utf8))
        try? input.fileHandleForWriting.close()
        process.waitUntilExit()
        suite.expect(AgentInputSupport.read(folder: AgentInputSupport.folder(home: home, profile: profile), now: Date()).requests.count == 1
                        && AgentInputSupport.read(folder: AgentInputSupport.folder(home: home, profile: standard), now: Date()).requests.isEmpty,
                     "the profile's hook writes its waits beside itself, not in the default profile")
        let workRemoved = (try? ClaudeHookSetup.disconnect(home: home, profile: profile)) != nil
        suite.expect(workRemoved && ClaudeHookSetup.status(home: home, profile: profile) == .notConnected
                        && !FileManager.default.fileExists(atPath: workHook.path),
                     "Remove clears the selected profile's hook")
    }
}
