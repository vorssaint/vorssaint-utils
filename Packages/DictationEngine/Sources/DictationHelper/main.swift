// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation
import DictationEngine

/// Line-oriented JSON helper so Vorssaint can run WhisperKit without linking
/// its SDK into the main swiftc build (SDK 26 vs WhisperKit on SDK 27).
@main
enum DictationHelperMain {
    static func main() async {
        let engine = WhisperKitEngine()
        let emitter = LineEmitter()

        engine.onModelStateChange = { state in
            switch state {
            case .unloaded:
                emitter.emit(["event": "state", "state": "unloaded"])
            case .downloading(let progress):
                emitter.emit(["event": "state", "state": "downloading", "progress": progress])
            case .downloaded:
                emitter.emit(["event": "state", "state": "downloaded"])
            case .loading:
                emitter.emit(["event": "state", "state": "loading"])
            case .ready:
                emitter.emit(["event": "state", "state": "ready"])
            case .failed(let message):
                emitter.emit(["event": "state", "state": "failed", "message": message])
            }
        }
        engine.onPartialText = { text in
            emitter.emit(["event": "partial", "text": text])
        }

        emitter.emit(["event": "ready"])

        while let line = readLine(strippingNewline: true) {
            guard let data = line.data(using: .utf8),
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let cmd = json["cmd"] as? String else {
                emitter.emit(["event": "error", "message": "invalid command"])
                continue
            }

            switch cmd {
            case "prepare":
                let variantName = json["variant"] as? String ?? "base"
                let variant = SpeechModelVariant(rawValue: variantName) ?? .base
                let download = json["download"] as? Bool ?? false
                guard let basePath = json["downloadBase"] as? String else {
                    emitter.emit(["event": "error", "message": "downloadBase required"])
                    continue
                }
                do {
                    try await engine.prepare(
                        variant: variant,
                        downloadBase: URL(fileURLWithPath: basePath, isDirectory: true),
                        download: download)
                    emitter.emit(["event": "prepared"])
                } catch {
                    emitter.emit(["event": "error", "message": error.localizedDescription])
                }

            case "start":
                let detect = json["detectLanguage"] as? Bool ?? false
                let code = json["language"] as? String
                let preference: SpeechLanguagePreference
                if detect || code == nil {
                    preference = .detect
                } else {
                    preference = .appLanguage(code: code!)
                }
                do {
                    try await engine.startStreaming(language: preference)
                    emitter.emit(["event": "started"])
                } catch {
                    emitter.emit(["event": "error", "message": error.localizedDescription])
                }

            case "stop":
                let text = await engine.stopAndFinalize()
                emitter.emit(["event": "final", "text": text])

            case "unload":
                await engine.unload()
                emitter.emit(["event": "unloaded"])

            case "ping":
                emitter.emit(["event": "pong"])

            case "quit":
                await engine.unload()
                emitter.emit(["event": "bye"])
                return

            default:
                emitter.emit(["event": "error", "message": "unknown cmd \(cmd)"])
            }
        }
    }
}

private final class LineEmitter: @unchecked Sendable {
    private let lock = NSLock()
    private let stdout = FileHandle.standardOutput

    func emit(_ payload: [String: Any]) {
        guard JSONSerialization.isValidJSONObject(payload),
              let data = try? JSONSerialization.data(withJSONObject: payload),
              var line = String(data: data, encoding: .utf8) else { return }
        line.append("\n")
        guard let bytes = line.data(using: .utf8) else { return }
        lock.lock()
        defer { lock.unlock() }
        try? stdout.write(contentsOf: bytes)
    }
}
