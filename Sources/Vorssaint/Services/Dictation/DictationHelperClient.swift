// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// Talks to the bundled DictationHelper process over line-delimited JSON.
/// Keeps WhisperKit / DictationEngine out of the main app compile.
final class DictationHelperClient {
    var onModelState: ((DictationSupport.ModelState) -> Void)?
    var onPartialText: ((String) -> Void)?

    private var process: Process?
    private var stdin: FileHandle?
    private var stdout: FileHandle?
    private var lineBuffer = Data()
    private var waiters: [String: CheckedContinuation<[String: Any], Error>] = [:]
    private let lock = NSLock()

    var isRunning: Bool { process?.isRunning == true }

    func ensureRunning() throws {
        if process?.isRunning == true { return }
        guard let url = Bundle.main.url(forAuxiliaryExecutable: "DictationHelper")
                ?? Bundle.main.url(forResource: "DictationHelper", withExtension: nil)
                ?? helperURLBesideExecutable() else {
            throw DictationHelperError.helperMissing
        }

        let proc = Process()
        proc.executableURL = url
        let inPipe = Pipe()
        let outPipe = Pipe()
        proc.standardInput = inPipe
        proc.standardOutput = outPipe
        proc.standardError = Pipe()
        try proc.run()
        process = proc
        stdin = inPipe.fileHandleForWriting
        stdout = outPipe.fileHandleForReading
        lineBuffer.removeAll(keepingCapacity: true)

        // Non-blocking chunked reads — byte-at-a-time `readData` on a Task
        // starved the cooperative pool while WhisperKit flooded progress lines.
        outPipe.fileHandleForReading.readabilityHandler = { [weak self] handle in
            self?.consumeStdout(handle.availableData)
        }
    }

    func prepare(variant: DictationSupport.ModelChoice, downloadBase: URL, download: Bool) async throws {
        try ensureRunning()
        _ = try await request([
            "cmd": "prepare",
            "variant": variant.rawValue,
            "downloadBase": downloadBase.path,
            "download": download,
        ], expect: "prepared", timeout: download ? 600 : 45)
    }

    func startStreaming(languageCode: String?, detectLanguage: Bool) async throws {
        try ensureRunning()
        var payload: [String: Any] = [
            "cmd": "start",
            "detectLanguage": detectLanguage,
        ]
        if let languageCode {
            payload["language"] = languageCode
        }
        _ = try await request(payload, expect: "started", timeout: 15)
    }

    func stopAndFinalize() async -> String {
        guard process?.isRunning == true else { return "" }
        do {
            let response = try await request(["cmd": "stop"], expect: "final", timeout: 8)
            return (response["text"] as? String) ?? ""
        } catch {
            return ""
        }
    }

    func unload() async {
        guard process?.isRunning == true else { return }
        _ = try? await request(["cmd": "unload"], expect: "unloaded", timeout: 8)
    }

    /// Fail any in-flight request and kill the helper so a stuck prepare cannot
    /// leave the UI hanging forever.
    func abort(reason: DictationHelperError = .cancelled) {
        failWaiters(reason)
        shutdown()
    }

    func shutdown() {
        stdout?.readabilityHandler = nil
        if process?.isRunning == true {
            try? send(["cmd": "quit"])
        }
        try? stdin?.close()
        stdin = nil
        stdout = nil
        lineBuffer.removeAll(keepingCapacity: false)
        process?.terminate()
        process = nil
        failWaiters(DictationHelperError.disconnected)
    }

    // MARK: - IO

    private func request(_ payload: [String: Any],
                         expect event: String,
                         timeout: TimeInterval) async throws -> [String: Any] {
        try await withThrowingTaskGroup(of: [String: Any].self) { group in
            group.addTask {
                try await self.sendAndWait(payload, expect: event)
            }
            group.addTask {
                let ns = UInt64(max(timeout, 0.5) * 1_000_000_000)
                try await Task.sleep(nanoseconds: ns)
                throw DictationHelperError.timeout
            }
            do {
                let result = try await group.next()!
                group.cancelAll()
                return result
            } catch {
                group.cancelAll()
                // Unblock the peer waiter and restart the helper so the next
                // session is not stuck behind a hung prepare/start.
                self.abort(reason: (error as? DictationHelperError) ?? .cancelled)
                throw error
            }
        }
    }

    private func sendAndWait(_ payload: [String: Any], expect event: String) async throws -> [String: Any] {
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                self.lock.lock()
                if let existing = self.waiters.removeValue(forKey: event) {
                    existing.resume(throwing: DictationHelperError.cancelled)
                }
                self.waiters[event] = continuation
                self.lock.unlock()
                do {
                    try self.send(payload)
                } catch {
                    self.lock.lock()
                    let waiter = self.waiters.removeValue(forKey: event)
                    self.lock.unlock()
                    waiter?.resume(throwing: error)
                }
            }
        } onCancel: {
            self.lock.lock()
            let waiter = self.waiters.removeValue(forKey: event)
            self.lock.unlock()
            waiter?.resume(throwing: DictationHelperError.cancelled)
        }
    }

    private func send(_ payload: [String: Any]) throws {
        guard let stdin else { throw DictationHelperError.disconnected }
        guard JSONSerialization.isValidJSONObject(payload),
              var data = try? JSONSerialization.data(withJSONObject: payload) else {
            throw DictationHelperError.invalidPayload
        }
        data.append(contentsOf: [0x0A])
        try stdin.write(contentsOf: data)
    }

    private func consumeStdout(_ data: Data) {
        if data.isEmpty {
            // EOF — helper died.
            failWaiters(DictationHelperError.disconnected)
            return
        }
        lineBuffer.append(data)
        while let newline = lineBuffer.firstIndex(of: 0x0A) {
            let lineData = lineBuffer.subdata(in: lineBuffer.startIndex..<newline)
            let next = lineBuffer.index(after: newline)
            lineBuffer.removeSubrange(lineBuffer.startIndex..<next)
            if let line = String(data: lineData, encoding: .utf8) {
                handleLine(line)
            }
        }
    }

    private func handleLine(_ line: String) {
        guard let data = line.data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let event = json["event"] as? String else { return }

        if event == "state" {
            onModelState?(parseState(json))
        } else if event == "partial", let text = json["text"] as? String {
            onPartialText?(text)
        } else if event == "error", let message = json["message"] as? String {
            onModelState?(.failed(message))
            failWaiters(DictationHelperError.remote(message))
        }

        lock.lock()
        let waiter = waiters.removeValue(forKey: event)
        lock.unlock()
        if let waiter {
            waiter.resume(returning: json)
        }
    }

    private func parseState(_ json: [String: Any]) -> DictationSupport.ModelState {
        switch json["state"] as? String {
        case "unloaded": return .unloaded
        case "downloading":
            return .downloading(progress: (json["progress"] as? Double) ?? 0)
        case "downloaded": return .downloaded
        case "loading": return .loading
        case "ready": return .ready
        case "failed": return .failed((json["message"] as? String) ?? "failed")
        default: return .unloaded
        }
    }

    private func failWaiters(_ error: Error) {
        lock.lock()
        let pending = waiters
        waiters.removeAll()
        lock.unlock()
        for (_, waiter) in pending {
            waiter.resume(throwing: error)
        }
    }

    private func helperURLBesideExecutable() -> URL? {
        guard let exec = Bundle.main.executableURL else { return nil }
        let url = exec.deletingLastPathComponent().appendingPathComponent("DictationHelper")
        return FileManager.default.isExecutableFile(atPath: url.path) ? url : nil
    }
}

enum DictationHelperError: Error, LocalizedError {
    case helperMissing
    case disconnected
    case invalidPayload
    case remote(String)
    case timeout
    case cancelled

    var errorDescription: String? {
        switch self {
        case .helperMissing: return "Dictation helper is missing from the app bundle."
        case .disconnected: return "Dictation helper disconnected."
        case .invalidPayload: return "Invalid dictation helper command."
        case .remote(let message): return message
        case .timeout: return "Dictation timed out while preparing the speech model."
        case .cancelled: return "Dictation cancelled."
        }
    }
}
