// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import Foundation

// MARK: - Protocol

/// The line-delimited JSON spoken with the `vorssaint-llm` helper
/// (Sources/LlamaCpp/vorssaint-llm.cpp documents every message).
enum LocalLanguageModelProtocol {
    struct Request: Encodable, Equatable {
        var op: String
        var id: Int?
        var model: String? = nil
        var context: Int? = nil
        var system: String? = nil
        var user: String? = nil
        var maxTokens: Int? = nil
        var stop: [String]? = nil
        var noThink: Bool? = nil
    }

    /// Any line the helper writes: the ready line, or a reply to a request.
    struct Message: Decodable, Equatable {
        var ready: Bool?
        var llama: String?
        var id: Int?
        var ok: Bool?
        var error: String?
        var text: String?
        var finish: String?
        var thinks: Bool?
        var promptTokens: Int?
        var reusedTokens: Int?
        var generatedTokens: Int?
        var promptMs: Int?
        var generateMs: Int?
    }

    /// Dictation's transcripts plus the instructions and the answer fit with room to spare.
    static let contextTokens = 4_096

    static func encode(_ request: Request) -> Data {
        let encoder = JSONEncoder()
        encoder.keyEncodingStrategy = .convertToSnakeCase
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        var data = (try? encoder.encode(request)) ?? Data("{}".utf8)
        data.append(0x0A)
        return data
    }

    static func decode(_ line: Data) -> Message? {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return try? decoder.decode(Message.self, from: line)
    }

    /// Takes the complete lines off the front of `buffer`, leaving a partial one in place.
    static func takeLines(from buffer: inout Data) -> [Data] {
        var lines: [Data] = []
        while let newline = buffer.firstIndex(of: 0x0A) {
            let line = buffer[buffer.startIndex..<newline]
            if !line.isEmpty { lines.append(Data(line)) }
            buffer = Data(buffer[buffer.index(after: newline)...])
        }
        return lines
    }

    /// Removes reasoning a "thinking" model wrote despite being asked not to: <think> blocks,
    /// Gemma 4's <|channel>…<channel|> thought, and anything gpt-oss wrote before its final channel.
    static func strippingThoughts(_ text: String) -> String {
        var result = text
        if let answer = result.range(of: "<|channel|>final<|message|>", options: .backwards) {
            result.removeSubrange(result.startIndex..<answer.upperBound)
        }
        for (openTag, closeTag) in [("<think>", "</think>"), ("<|channel>", "<channel|>")] {
            while let open = result.range(of: openTag) {
                if let close = result.range(of: closeTag, range: open.upperBound..<result.endIndex) {
                    result.removeSubrange(open.lowerBound..<close.upperBound)
                } else {
                    result.removeSubrange(open.lowerBound..<result.endIndex)
                }
            }
            if let strayClose = result.range(of: closeTag, options: .backwards) {
                result.removeSubrange(result.startIndex..<strayClose.upperBound)
            }
        }
        return result
    }
}

struct LocalLanguageModelReply: Equatable, Sendable {
    var text: String
    var finish: String
    var promptTokens: Int
    var reusedTokens: Int
    var generatedTokens: Int
    var promptMilliseconds: Int
    var generateMilliseconds: Int
}

enum LocalLanguageModelRunnerError: Error, Equatable, Sendable {
    case helperMissing, launchFailed(String), helperExited, failed(String), malformedReply
}

// MARK: - Runner

/// Runs the bundled `vorssaint-llm` helper and keeps the model loaded between dictations.
/// The process starts with the first request, starts again after it ends or dies, and is
/// ended after `idleTimeout` without requests (or when the app quits) to free its memory.
/// Everything that touches the process runs on `queue`.
final class LocalLanguageModelRunner: @unchecked Sendable {
    static let helperName = "vorssaint-llm"
    static let shared = LocalLanguageModelRunner(helperURL: bundledHelperURL()) {
        DictationPreferences.load().correctorKeepLoaded.seconds
    }

    /// `Contents/Helpers/vorssaint-llm` inside the app.
    static func bundledHelperURL(bundle: Bundle = .main) -> URL? {
        let url = bundle.bundleURL.appendingPathComponent("Contents/Helpers/\(helperName)")
        return FileManager.default.isExecutableFile(atPath: url.path) ? url : nil
    }

    let helperURL: URL?
    /// Read each time the helper goes quiet, so a changed setting applies to the next wait.
    private let idleTimeout: @Sendable () -> TimeInterval
    /// Warmed for a correction that hasn't come yet; with no keep time it still waits for it.
    private var awaitingUse = false
    /// How long a cancelled request may take to stop before the helper is ended.
    private let cancelGrace: TimeInterval
    private let queue = DispatchQueue(label: "com.vorssaint.dictation.local-language-model", qos: .userInitiated)

    private var process: Process?
    private var input: FileHandle?
    private var buffer = Data()
    private var nextID = 1
    private var pending: [Int: (Result<LocalLanguageModelProtocol.Message, Error>) -> Void] = [:]
    /// Generate requests not yet written, and those of them cancelled already.
    private var unstartedIDs: Set<Int> = [], cancelledBeforeStart: Set<Int> = []
    /// Written and cancelled: the helper's late reply is dropped.
    private var awaitingCancel: Set<Int> = []
    private var loadedModelPath: String?
    private var loadingModelPath: String?
    private var idleTimer: DispatchWorkItem?
    private var observesTermination = false

    init(helperURL: URL?, cancelGrace: TimeInterval = 3, idleTimeout: @escaping @Sendable () -> TimeInterval) {
        self.helperURL = helperURL; self.idleTimeout = idleTimeout; self.cancelGrace = cancelGrace
    }

    convenience init(helperURL: URL?, idleTimeout: TimeInterval = DictationKeepLoaded.correctorDefault.seconds, cancelGrace: TimeInterval = 3) {
        self.init(helperURL: helperURL, cancelGrace: cancelGrace) { idleTimeout }
    }

    var isRunning: Bool { queue.sync { process != nil } }

    /// Whether `model` is loaded (or loading) in a running helper.
    func hasLoaded(_ model: URL) -> Bool {
        queue.sync { process != nil && (loadedModelPath == model.path || loadingModelPath == model.path) }
    }

    /// Starts the helper, loads the model and evaluates the instructions, so the
    /// correction that follows only has to read the transcript.
    func prewarm(model: URL, system: String) {
        queue.async { [self] in
            guard ensureProcess() == nil else { return }
            let id = allocateID()
            pending[id] = { _ in }
            awaitingUse = true
            ensureLoaded(model)
            write(.init(op: "warm", id: id, system: system))
        }
    }

    func generate(model: URL, system: String, user: String, maxTokens: Int, stop: [String]) async throws -> LocalLanguageModelReply {
        let id = queue.sync { () -> Int in let id = allocateID(); unstartedIDs.insert(id); return id }
        let message: LocalLanguageModelProtocol.Message = try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                queue.async { [self] in
                    unstartedIDs.remove(id)
                    if cancelledBeforeStart.remove(id) != nil { return continuation.resume(throwing: CancellationError()) }
                    if let error = ensureProcess() { return continuation.resume(throwing: error) }
                    awaitingUse = false
                    // Writing the load request can synchronously fail and drain all pending replies.
                    pending[id] = { continuation.resume(with: $0) }
                    ensureLoaded(model)
                    write(.init(op: "generate", id: id, system: system, user: user, maxTokens: maxTokens,
                                stop: stop, noThink: true))
                }
            }
        } onCancel: {
            queue.async { [self] in cancel(id) }
        }
        guard message.ok == true else { throw LocalLanguageModelRunnerError.failed(message.error ?? "") }
        guard let text = message.text else { throw LocalLanguageModelRunnerError.malformedReply }
        return LocalLanguageModelReply(
            text: text, finish: message.finish ?? "", promptTokens: message.promptTokens ?? 0,
            reusedTokens: message.reusedTokens ?? 0, generatedTokens: message.generatedTokens ?? 0,
            promptMilliseconds: message.promptMs ?? 0, generateMilliseconds: message.generateMs ?? 0)
    }

    /// Ends the helper and frees the model's memory. A later request starts it again.
    func shutDown() { queue.async { [self] in stop() } }

    // MARK: Queue-confined

    private func allocateID() -> Int { defer { nextID += 1 }; return nextID }

    private func ensureProcess() -> Error? {
        idleTimer?.cancel(); idleTimer = nil
        if process != nil { return nil }
        guard let helperURL else { return LocalLanguageModelRunnerError.helperMissing }
        let child = Process()
        child.executableURL = helperURL
        child.arguments = []
        // Nothing from the app's environment: ggml reads variables that load code or run a debugger.
        child.environment = [:]
        let stdin = Pipe(), stdout = Pipe()
        child.standardInput = stdin
        child.standardOutput = stdout
        child.standardError = FileHandle.nullDevice
        child.qualityOfService = .userInitiated
        // Writing to a helper that just died must fail, not raise SIGPIPE in the app.
        _ = fcntl(stdin.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)
        stdout.fileHandleForReading.readabilityHandler = { [weak self, weak child] handle in
            let data = handle.availableData
            guard let self else { return }
            self.queue.async {
                guard let child, child === self.process else { return }
                if data.isEmpty { handle.readabilityHandler = nil; self.ended(child) } else { self.received(data) }
            }
        }
        child.terminationHandler = { [weak self] ended in
            guard let self else { return }
            self.queue.async { self.ended(ended) }
        }
        do { try child.run() } catch {
            stdout.fileHandleForReading.readabilityHandler = nil
            return LocalLanguageModelRunnerError.launchFailed(error.localizedDescription)
        }
        process = child; input = stdin.fileHandleForWriting; buffer = Data()
        loadedModelPath = nil; loadingModelPath = nil
        observeTerminationIfNeeded()
        return nil
    }

    private func ensureLoaded(_ model: URL) {
        guard loadedModelPath != model.path, loadingModelPath != model.path else { return }
        let id = allocateID(), path = model.path
        loadingModelPath = path; loadedModelPath = nil
        pending[id] = { [weak self] result in
            guard let self else { return }
            if self.loadingModelPath == path { self.loadingModelPath = nil }
            if case .success(let message) = result, message.ok == true { self.loadedModelPath = path }
        }
        write(.init(op: "load", id: id, model: path, context: LocalLanguageModelProtocol.contextTokens))
    }

    private func write(_ request: LocalLanguageModelProtocol.Request) {
        guard let input else { return }
        do { try input.write(contentsOf: LocalLanguageModelProtocol.encode(request)) }
        catch { if let process { ended(process) } }
    }

    private func received(_ data: Data) {
        buffer.append(data)
        for line in LocalLanguageModelProtocol.takeLines(from: &buffer) {
            guard let message = LocalLanguageModelProtocol.decode(line), let id = message.id, id >= 0 else { continue }
            if awaitingCancel.remove(id) != nil { continue }
            pending.removeValue(forKey: id)?(.success(message))
        }
        scheduleIdleStopIfQuiet()
    }

    private func cancel(_ id: Int) {
        if unstartedIDs.contains(id) { cancelledBeforeStart.insert(id); return }
        guard let reply = pending.removeValue(forKey: id) else { return }   // already answered
        reply(.failure(CancellationError()))
        awaitingCancel.insert(id)
        write(.init(op: "cancel", id: id))
        // A helper that doesn't stop in time is ended; the next request starts a new one.
        let stuck = process
        queue.asyncAfter(deadline: .now() + cancelGrace) { [weak self] in
            guard let self, let stuck, stuck === self.process, self.awaitingCancel.contains(id) else { return }
            self.stop()
        }
    }

    private func ended(_ child: Process) {
        guard child === process else { return }
        process = nil; input = nil; buffer = Data()
        loadedModelPath = nil; loadingModelPath = nil; awaitingCancel.removeAll()
        idleTimer?.cancel(); idleTimer = nil
        let replies = pending; pending.removeAll()
        for (_, reply) in replies.sorted(by: { $0.key < $1.key }) { reply(.failure(LocalLanguageModelRunnerError.helperExited)) }
    }

    private func stop() {
        guard let child = process else { return }
        write(.init(op: "quit", id: nil))
        try? input?.close()
        ended(child)
        if child.isRunning {
            queue.asyncAfter(deadline: .now() + 2) { if child.isRunning { child.terminate() } }
        }
    }

    private func scheduleIdleStopIfQuiet() {
        guard pending.isEmpty, process != nil else { return }
        idleTimer?.cancel()
        let timer = DispatchWorkItem { [weak self] in
            guard let self, self.pending.isEmpty else { return }
            self.stop()
        }
        idleTimer = timer
        queue.asyncAfter(deadline: .now() + DictationKeepLoaded.delay(idleTimeout(), afterUse: !awaitingUse), execute: timer)
    }

    private func observeTerminationIfNeeded() {
        guard !observesTermination else { return }
        observesTermination = true
        NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: nil) { [weak self] _ in
            guard let self else { return }
            self.queue.sync { self.stop() }
        }
    }
}
