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
    private var readTask: Task<Void, Never>?
    private var waiters: [String: CheckedContinuation<[String: Any], Error>] = [:]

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

        readTask = Task { [weak self] in
            let handle = outPipe.fileHandleForReading
            while !Task.isCancelled {
                guard let line = self?.readLine(from: handle) else { break }
                self?.handleLine(line)
            }
        }
    }

    func prepare(variant: DictationSupport.ModelChoice, downloadBase: URL, download: Bool) async throws {
        try ensureRunning()
        _ = try await request([
            "cmd": "prepare",
            "variant": variant.rawValue,
            "downloadBase": downloadBase.path,
            "download": download,
        ], expect: "prepared")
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
        _ = try await request(payload, expect: "started")
    }

    func stopAndFinalize() async -> String {
        guard process?.isRunning == true else { return "" }
        do {
            let response = try await request(["cmd": "stop"], expect: "final")
            return (response["text"] as? String) ?? ""
        } catch {
            return ""
        }
    }

    func unload() async {
        guard process?.isRunning == true else { return }
        _ = try? await request(["cmd": "unload"], expect: "unloaded")
    }

    func shutdown() {
        if process?.isRunning == true {
            try? send(["cmd": "quit"])
        }
        readTask?.cancel()
        readTask = nil
        try? stdin?.close()
        stdin = nil
        process?.terminate()
        process = nil
        for (_, waiter) in waiters {
            waiter.resume(throwing: DictationHelperError.disconnected)
        }
        waiters.removeAll()
    }

    // MARK: - IO

    private func request(_ payload: [String: Any], expect event: String) async throws -> [String: Any] {
        try await withCheckedThrowingContinuation { continuation in
            waiters[event] = continuation
            do {
                try send(payload)
            } catch {
                waiters.removeValue(forKey: event)
                continuation.resume(throwing: error)
            }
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

        if let waiter = waiters.removeValue(forKey: event) {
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
        let pending = waiters
        waiters.removeAll()
        for (_, waiter) in pending {
            waiter.resume(throwing: error)
        }
    }

    private func readLine(from handle: FileHandle) -> String? {
        var buffer = Data()
        while true {
            let chunk = handle.readData(ofLength: 1)
            if chunk.isEmpty { return buffer.isEmpty ? nil : String(data: buffer, encoding: .utf8) }
            if chunk[0] == 0x0A {
                return String(data: buffer, encoding: .utf8)
            }
            buffer.append(chunk)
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

    var errorDescription: String? {
        switch self {
        case .helperMissing: return "Dictation helper is missing from the app bundle."
        case .disconnected: return "Dictation helper disconnected."
        case .invalidPayload: return "Invalid dictation helper command."
        case .remote(let message): return message
        }
    }
}
