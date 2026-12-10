// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

// Optional native ACP terminal client. It owns only sessions explicitly
// started/resumed here; it never attaches to another running Cursor process.
import Darwin
import Foundation

private var interrupted: Int32 = 0
private let cancelled: [String: Any] = ["outcome": ["outcome": "cancelled"]]

private func display(_ text: String) {
    let safe = text.unicodeScalars.filter { !CharacterSet.controlCharacters.contains($0) || $0 == "\n" || $0 == "\t" }
    FileHandle.standardOutput.write(Data(String(String.UnicodeScalarView(safe)).utf8))
}

private struct Options {
    var cwd = FileManager.default.currentDirectoryPath
    var agent = "agent"
    var resume: String?
    var prompt: String?
    var helper: String
    var socket: String
    init() throws {
        #if VORSSAINT_DEVELOPMENT
        let variant = "developer"
        #else
        let variant = "release"
        #endif
        let executable = URL(fileURLWithPath: CommandLine.arguments[0]).standardizedFileURL
        helper = executable.deletingLastPathComponent().appendingPathComponent("vorssaint-agent-hook").path
        socket = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".vorssaint-agent-hooks/\(variant).sock").path
        let arguments = Array(CommandLine.arguments.dropFirst())
        if arguments == ["--help"] {
            display("""
            Usage: vorssaint-cursor [--resume SESSION] [--cwd PATH] [--prompt TEXT]
                                   [--agent PATH] [--helper PATH] [--socket PATH]
            Launches Cursor's official `agent acp` with its existing CLI login.
            Type messages, /cancel, or /quit. While the notch waits, press Enter
            to answer in this terminal. Choice questions accept option numbers.
            Cursor ACP does not expose free-text answers to its choice questions.

            """)
            exit(0)
        }
        guard arguments.count % 2 == 0 else { throw ClientError.message("Use --help for arguments.") }
        var seen = Set<String>()
        for index in stride(from: 0, to: arguments.count, by: 2) {
            let key = arguments[index], value = arguments[index + 1]
            guard seen.insert(key).inserted, !value.isEmpty else { throw ClientError.message("Invalid or duplicate argument.") }
            switch key {
            case "--cwd": cwd = URL(fileURLWithPath: value).standardizedFileURL.path
            case "--agent": agent = value
            case "--resume": resume = value
            case "--prompt": prompt = value
            case "--helper": helper = value
            case "--socket": socket = value
            default: throw ClientError.message("Unknown argument: \(key)")
            }
        }
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: cwd, isDirectory: &isDirectory), isDirectory.boolValue else {
            throw ClientError.message("The working directory does not exist.")
        }
    }
}

private enum ClientError: Error { case message(String) }

private final class Reader {
    let handle: FileHandle
    var bytes = Data()
    var ended = false
    init(_ handle: FileHandle) {
        self.handle = handle
        _ = fcntl(handle.fileDescriptor, F_SETFL, fcntl(handle.fileDescriptor, F_GETFL) | O_NONBLOCK)
    }
    func lines(limit: Int) throws -> [Data] {
        var buffer = [UInt8](repeating: 0, count: 8192)
        while true {
            let count = Darwin.read(handle.fileDescriptor, &buffer, buffer.count)
            if count == 0 { ended = true; break }
            if count < 0 {
                if errno == EINTR { continue }
                if errno == EAGAIN || errno == EWOULDBLOCK { break }
                throw ClientError.message("The ACP pipe disconnected.")
            }
            bytes.append(contentsOf: buffer.prefix(count))
            guard bytes.count <= limit else { throw ClientError.message("An ACP frame exceeds the size limit.") }
        }
        var result: [Data] = []
        while let newline = bytes.firstIndex(of: 10) {
            result.append(Data(bytes[..<newline]))
            bytes.removeSubrange(...newline)
        }
        if ended && !bytes.isEmpty { result.append(bytes); bytes.removeAll() }
        return result
    }
}

private struct Incoming {
    let id: Any
    let key: String
    let method: String
    let params: [String: Any]
}

/// A bounded metadata queue keeps monitoring off the terminal input path.
private final class MonitorRelay {
    let options: Options
    let queue = DispatchQueue(label: "app.vorssaint.cursor-monitor")
    private let lock = NSLock()
    private var pending: [Data] = []
    private var draining = false
    private var closeDeadline: TimeInterval?

    init(_ options: Options) { self.options = options }

    func send(_ event: [String: Any]) {
        guard let data = try? JSONSerialization.data(withJSONObject: event), data.count <= 8192 else { return }
        if event["status"] as? String == "ended" {
            // Let ordinary events drain for a bounded time. Even under load,
            // the last queued state (usually completed) precedes closure.
            lock.withLock { closeDeadline = ProcessInfo.processInfo.systemUptime + 2.5 }
            queue.sync { deliver(data) }
            return
        }
        lock.withLock {
            if pending.count == 16 { pending.removeLast() }
            pending.append(data)
            if !draining {
                draining = true
                queue.async { [self] in drain() }
            }
        }
    }

    private func drain() {
        while let data = lock.withLock({ () -> Data? in
            guard !pending.isEmpty else { draining = false; return nil }
            if let closeDeadline, ProcessInfo.processInfo.systemUptime >= closeDeadline, pending.count > 1 {
                pending.removeFirst(pending.count - 1)
            }
            return pending.removeFirst()
        }) {
            deliver(data)
        }
    }

    private func deliver(_ data: Data) {
        let process = Process(), pipe = Pipe(), ended = DispatchSemaphore(value: 0)
        process.executableURL = URL(fileURLWithPath: options.helper)
        process.arguments = ["--socket", options.socket, "--provider", "cursor", "--event", "SessionMonitor"]
        process.standardInput = pipe
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        process.terminationHandler = { _ in ended.signal() }
        do {
            try process.run()
            pipe.fileHandleForReading.closeFile()
            try pipe.fileHandleForWriting.write(contentsOf: data)
            pipe.fileHandleForWriting.closeFile()
            if ended.wait(timeout: .now() + 2) == .timedOut, process.isRunning { process.terminate() }
        } catch { if process.isRunning { process.terminate() } }
    }

}

private final class Client {
    let options: Options
    let monitor: MonitorRelay
    let process = Process()
    let input = Pipe()
    let output = Pipe()
    var reader: Reader!
    var terminal: Reader!
    var session = ""
    var sequence = 0
    var requestID = ""
    var phase = "initialize"
    var phaseStarted = Date()
    var loadSupported = false
    var finished = false
    var exitStatus: Int32 = 0
    var queued: [Incoming] = []
    var active: Incoming?
    var terminalQuestion = 0
    var terminalAnswers: [[String: Any]] = []
    var monitorStarted = false
    var monitorStatus = "opened"
    var monitorDetail = ""
    var lastMonitor = Date.distantPast

    init(_ options: Options) { self.options = options; monitor = MonitorRelay(options) }

    func run() throws {
        process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        process.arguments = [options.agent, "acp"]
        process.environment = ProcessInfo.processInfo.environment.merging(["VORSSAINT_CURSOR_ACP": "1"]) { _, new in new }
        process.currentDirectoryURL = URL(fileURLWithPath: options.cwd)
        process.standardInput = input
        process.standardOutput = output
        process.standardError = FileHandle.standardError
        try process.run()
        input.fileHandleForReading.closeFile()
        output.fileHandleForWriting.closeFile()
        reader = Reader(output.fileHandleForReading)
        let flags = fcntl(STDIN_FILENO, F_GETFL)
        terminal = Reader(FileHandle.standardInput)
        defer {
            if monitorStarted { publish("ended") }
            _ = fcntl(STDIN_FILENO, F_SETFL, flags)
            input.fileHandleForWriting.closeFile()
            if process.isRunning { process.terminate() }
        }
        send("initialize", ["protocolVersion": 1,
            "clientCapabilities": ["fs": ["readTextFile": false, "writeTextFile": false], "terminal": false],
            "clientInfo": ["name": "vorssaint-cursor", "version": "1.0.0"]])
        while !finished {
            if interrupted != 0 { interrupted = 0; cancelTurn(); finished = true; break }
            var descriptors = [pollfd(fd: reader.handle.fileDescriptor, events: Int16(POLLIN), revents: 0)]
            if !terminal.ended { descriptors.append(pollfd(fd: STDIN_FILENO, events: Int16(POLLIN), revents: 0)) }
            _ = poll(&descriptors, nfds_t(descriptors.count), 100)
            for line in try reader.lines(limit: 8 * 1024 * 1024) {
                guard let message = (try? JSONSerialization.jsonObject(with: line)) as? [String: Any],
                      message["jsonrpc"] as? String == "2.0" else { throw ClientError.message("Invalid ACP JSON-RPC frame.") }
                receive(message)
            }
            if reader.ended { finished = true; if phase != "idle" { exitStatus = 1 }; break }
            // Early piped input stays buffered until the session is ready.
            if phase == "idle" || active != nil || phase == "prompt" {
                for line in try terminal.lines(limit: 128 * 1024) {
                    handleLine(String(decoding: line, as: UTF8.self).trimmingCharacters(in: .newlines))
                    if finished { break }
                }
            }
            if monitorStarted, Date().timeIntervalSince(lastMonitor) >= 15 { publish(monitorStatus, detail: monitorDetail) }
            if let active, terminal.ended { complete(active, cancelled) }
            if phase == "idle" && terminal.ended { finished = true }
            if !["idle", "prompt"].contains(phase), Date().timeIntervalSince(phaseStarted) > 60 {
                throw ClientError.message("Cursor ACP initialization timed out. Run `agent login` first.")
            }
        }
    }

    func write(_ object: [String: Any]) {
        guard let data = try? JSONSerialization.data(withJSONObject: object) else { return }
        do { try input.fileHandleForWriting.write(contentsOf: data + Data([10])) }
        catch { finished = true; exitStatus = 1 }
    }

    func send(_ method: String, _ params: [String: Any]) {
        sequence += 1
        requestID = "vorssaint-\(sequence)"
        phaseStarted = Date()
        write(["jsonrpc": "2.0", "id": requestID, "method": method, "params": params])
    }

    func receive(_ message: [String: Any]) {
        if let method = message["method"] as? String {
            let params = message["params"] as? [String: Any] ?? [:]
            if let id = message["id"] {
                guard let data = try? JSONSerialization.data(withJSONObject: [id]), data.count <= 256 else { return }
                let key = String(decoding: data, as: UTF8.self)
                if !["session/request_permission", "cursor/ask_question", "cursor/create_plan"].contains(method) {
                    write(["jsonrpc": "2.0", "id": id, "error": ["code": -32601, "message": "Unsupported client method"]])
                    return
                }
                let request = Incoming(id: id, key: key, method: method, params: params)
                guard !session.isEmpty, phase == "prompt", queued.count < 32,
                      params["sessionId"] == nil || params["sessionId"] as? String == session else {
                    respond(request, cancelled); return
                }
                guard active?.key != key, !queued.contains(where: { $0.key == key }) else { return }
                queued.append(request)
                nextInteraction()
            } else if method == "session/update", params["sessionId"] as? String == session,
                      let update = params["update"] as? [String: Any] {
                if update["sessionUpdate"] as? String == "agent_message_chunk",
                   let content = update["content"] as? [String: Any], let text = content["text"] as? String { display(text) }
                if update["sessionUpdate"] as? String == "tool_call", let title = update["title"] as? String { display("\n[\(title)]\n") }
                if update["sessionUpdate"] as? String == "tool_call", let title = update["title"] as? String {
                    publish("working", detail: String(title.prefix(128)))
                }
            }
            return
        }
        guard message["id"] as? String == requestID else { return }
        if let error = message["error"] as? [String: Any] {
            display("\nCursor: \(error["message"] as? String ?? "ACP request failed")\n")
            clearInteractions()
            if phase == "prompt" { publish("idle"); ready() } else { finished = true; exitStatus = 1 }
            return
        }
        guard let result = message["result"] as? [String: Any] else { return }
        switch phase {
        case "initialize":
            guard result["protocolVersion"] as? Int == 1 else { display("Unsupported ACP protocol version.\n"); finished = true; exitStatus = 1; return }
            loadSupported = (result["agentCapabilities"] as? [String: Any])?["loadSession"] as? Bool == true
            phase = "authenticate"
            send("authenticate", ["methodId": "cursor_login"])
        case "authenticate":
            var params: [String: Any] = ["cwd": options.cwd, "mcpServers": []]
            if let resume = options.resume {
                guard loadSupported else { display("This Cursor version cannot resume ACP sessions.\n"); finished = true; exitStatus = 1; return }
                session = resume
                params["sessionId"] = resume
                phase = "session/load"
            } else { phase = "session/new" }
            send(phase, params)
        case "session/new", "session/load":
            if phase == "session/new" { session = result["sessionId"] as? String ?? "" }
            guard !session.isEmpty, session.utf8.count <= 256 else { finished = true; exitStatus = 1; return }
            monitorStarted = true
            publish("opened")
            display("\nCursor session: \(session)\n/cancel interrupts the turn; /quit exits.\n")
            if let prompt = options.prompt { promptTurn(prompt) } else { ready() }
        case "prompt":
            clearInteractions()
            publish(result["stopReason"] as? String == "cancelled" ? "idle" : "completed")
            display("\n[\(result["stopReason"] as? String ?? "completed")]\n")
            if options.prompt != nil { finished = true } else { ready() }
        default: break
        }
    }

    func ready() { phase = "idle"; display("\nYou> ") }
    func publish(_ status: String, detail: String = "") {
        guard monitorStarted else { return }
        monitorStatus = status
        monitorDetail = detail
        lastMonitor = Date()
        monitor.send(["hook_event_name": "SessionMonitor", "session_id": session,
                      "status": status, "cwd": options.cwd, "detail": detail, "process_id": getpid()])
    }
    func promptTurn(_ text: String) {
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { ready(); return }
        phase = "prompt"
        publish("working")
        send("session/prompt", ["sessionId": session, "prompt": [["type": "text", "text": text]]])
    }

    func handleLine(_ line: String) {
        if line == "/quit" { cancelTurn(); finished = true; return }
        if line == "/cancel" { cancelTurn(); return }
        if let active {
            answerTerminal(active, line)
        } else if phase == "idle" { promptTurn(line) }
        else if !line.isEmpty { display("\nA turn is running. Use /cancel, or wait for the next You> prompt.\n") }
    }

    func nextInteraction() {
        guard active == nil, !queued.isEmpty else { return }
        let request = queued.removeFirst()
        active = request
        terminalQuestion = 0
        terminalAnswers = []
        publish("waiting")
        showTerminal(request)
    }

    func respond(_ request: Incoming, _ result: [String: Any]) {
        write(["jsonrpc": "2.0", "id": request.id, "result": result])
    }

    func complete(_ request: Incoming, _ result: [String: Any]) {
        respond(request, result)
        active = nil
        if queued.isEmpty { publish("working") }
        nextInteraction()
    }

    func clearInteractions() {
        if let active { respond(active, cancelled) }
        for request in queued { respond(request, cancelled) }
        active = nil
        queued.removeAll()
    }

    func cancelTurn() {
        if phase == "prompt" {
            write(["jsonrpc": "2.0", "method": "session/cancel", "params": ["sessionId": session]])
            clearInteractions()
            display("\n[Cancellation requested]\n")
        }
    }

    func showTerminal(_ request: Incoming) {
        switch request.method {
        case "session/request_permission":
            let call = request.params["toolCall"] as? [String: Any] ?? [:]
            if let data = try? JSONSerialization.data(withJSONObject: call, options: [.prettyPrinted, .sortedKeys]) {
                display("\n" + String(decoding: data, as: UTF8.self) + "\n")
            }
            let options = request.params["options"] as? [[String: Any]] ?? []
            for (index, option) in options.enumerated() {
                display("\(index + 1). \(option["name"] as? String ?? option["optionId"] as? String ?? "") [\(option["kind"] as? String ?? "")]\n")
            }
            display("Choose a number, or /skip to cancel: ")
        case "cursor/create_plan":
            display("\n\(request.params["name"] as? String ?? "Plan")\n\(request.params["plan"] as? String ?? "")\nAccept this plan? [yes/no; /skip cancels]: ")
        case "cursor/ask_question":
            let questions = request.params["questions"] as? [[String: Any]] ?? []
            guard questions.indices.contains(terminalQuestion) else { complete(request, cancelled); return }
            let question = questions[terminalQuestion]
            display("\n\(question["prompt"] as? String ?? "Question")\n")
            for (index, option) in (question["options"] as? [[String: Any]] ?? []).enumerated() {
                display("\(index + 1). \(option["label"] as? String ?? "")\n")
            }
            display(question["allowMultiple"] as? Bool == true
                ? "Choose numbers separated by commas (/skip skips all questions): "
                : "Choose one number (/skip skips all questions): ")
        default: complete(request, cancelled)
        }
    }

    func answerTerminal(_ request: Incoming, _ line: String) {
        let value = line.trimmingCharacters(in: .whitespacesAndNewlines)
        if value == "/skip" {
            complete(request, request.method == "cursor/ask_question" ? ["outcome": ["outcome": "skipped"]] : cancelled)
            return
        }
        var result: [String: Any]?
        if request.method == "session/request_permission" {
            let options = request.params["options"] as? [[String: Any]] ?? []
            if let number = Int(value), options.indices.contains(number - 1), let id = options[number - 1]["optionId"] as? String {
                result = ["outcome": ["outcome": "selected", "optionId": id]]
            }
        } else if request.method == "cursor/create_plan", ["yes", "no"].contains(value.lowercased()) {
            result = ["outcome": ["outcome": value.lowercased() == "yes" ? "accepted" : "rejected"]]
        } else if request.method == "cursor/ask_question" {
            let questions = request.params["questions"] as? [[String: Any]] ?? []
            guard questions.indices.contains(terminalQuestion) else { complete(request, cancelled); return }
            let question = questions[terminalQuestion], options = question["options"] as? [[String: Any]] ?? []
            let parts = value.split(separator: ",", omittingEmptySubsequences: false)
            let numbers = parts.compactMap { Int($0.trimmingCharacters(in: .whitespaces)) }
            if !numbers.isEmpty, numbers.count == parts.count, Set(numbers).count == numbers.count,
               question["allowMultiple"] as? Bool == true || numbers.count == 1,
               numbers.allSatisfy({ options.indices.contains($0 - 1) }), let id = question["id"] as? String {
                let ids = numbers.compactMap { options[$0 - 1]["id"] as? String }
                guard ids.count == numbers.count else { complete(request, cancelled); return }
                terminalAnswers.append(["questionId": id, "selectedOptionIds": ids])
                terminalQuestion += 1
                if terminalQuestion < questions.count { showTerminal(request); return }
                result = ["outcome": ["outcome": "answered", "answers": terminalAnswers]]
            }
        }
        if let result, valid(result, for: request) { complete(request, result) }
        else { display("\nNo decision sent. Enter a listed choice.\n"); showTerminal(request) }
    }

    func valid(_ result: [String: Any], for request: Incoming) -> Bool {
        guard let outcome = result["outcome"] as? [String: Any], let type = outcome["outcome"] as? String else { return false }
        if type == "cancelled" { return true }
        switch request.method {
        case "session/request_permission":
            guard type == "selected", let id = outcome["optionId"] as? String else { return false }
            return (request.params["options"] as? [[String: Any]] ?? []).contains { $0["optionId"] as? String == id }
        case "cursor/create_plan": return ["accepted", "rejected"].contains(type)
        case "cursor/ask_question":
            if type == "skipped" { return true }
            guard type == "answered", let answers = outcome["answers"] as? [[String: Any]],
                  let questions = request.params["questions"] as? [[String: Any]], !questions.isEmpty,
                  answers.count == questions.count else { return false }
            var seen = Set<String>()
            return answers.allSatisfy { answer in
                guard let id = answer["questionId"] as? String, seen.insert(id).inserted,
                      let question = questions.first(where: { $0["id"] as? String == id }),
                      let ids = answer["selectedOptionIds"] as? [String], !ids.isEmpty,
                      Set(ids).count == ids.count, question["allowMultiple"] as? Bool == true || ids.count == 1 else { return false }
                let options = question["options"] as? [[String: Any]] ?? []
                return ids.allSatisfy { id in options.contains { $0["id"] as? String == id } }
            }
        default: return false
        }
    }
}

signal(SIGPIPE, SIG_IGN)
signal(SIGINT) { _ in interrupted = 1 }
signal(SIGTERM) { _ in interrupted = 1 }
do {
    let client = Client(try Options())
    try client.run()
    exit(client.exitStatus)
} catch ClientError.message(let message) {
    display("\n\(message)\n")
    exit(1)
} catch {
    display("\nCould not start Cursor ACP. Check `agent login` and the --agent path.\n")
    exit(1)
}
