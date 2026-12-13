// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AVFoundation
import AppKit

final class NotchAlarmAlert: NSObject, AVAudioPlayerDelegate {
    private var ringPlayer: AVAudioPlayer?
    private var ringFallbackSound: NSSound?
    private var previewPlayer: AVAudioPlayer?
    private var previewFallbackSound: NSSound?
    private var previewEndHandler: (() -> Void)?

    var isPreviewing: Bool {
        previewPlayer?.isPlaying == true || previewFallbackSound?.isPlaying == true
    }

    func startRinging(sound: NotchAlarmSound, volume: Double) {
        stopPreview()
        stopRinging()
        let url = sound.resolvedURL()
        let clampedVolume = Float(NotchAlarmSupport.sanitizedVolume(volume))

        if let player = try? AVAudioPlayer(contentsOf: url) {
            player.volume = clampedVolume
            player.numberOfLoops = -1
            player.prepareToPlay()
            if player.play() {
                ringPlayer = player
                return
            }
        }
        if let fallback = NSSound(contentsOf: url, byReference: false) {
            fallback.volume = clampedVolume
            fallback.loops = true
            fallback.play()
            ringFallbackSound = fallback
        } else {
            NSSound.beep()
        }
    }

    func stopRinging() {
        ringPlayer?.stop()
        ringPlayer = nil
        ringFallbackSound?.stop()
        ringFallbackSound = nil
    }

    func preview(sound: NotchAlarmSound, volume: Double, onFinish: (() -> Void)? = nil) {
        stopPreview()
        let url = sound.resolvedURL()
        let clampedVolume = Float(NotchAlarmSupport.sanitizedVolume(volume))
        previewEndHandler = onFinish

        if let player = try? AVAudioPlayer(contentsOf: url) {
            player.volume = clampedVolume
            player.numberOfLoops = 0
            player.delegate = self
            player.prepareToPlay()
            if player.play() {
                previewPlayer = player
                return
            }
        }
        if let fallback = NSSound(contentsOf: url, byReference: false) {
            fallback.volume = clampedVolume
            fallback.loops = false
            fallback.play()
            previewFallbackSound = fallback
        } else {
            NSSound.beep()
            onFinish?()
            previewEndHandler = nil
        }
    }

    func stopPreview() {
        previewPlayer?.delegate = nil
        previewPlayer?.stop()
        previewPlayer = nil
        previewFallbackSound?.stop()
        previewFallbackSound = nil
        previewEndHandler = nil
    }

    func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        guard player === previewPlayer else { return }
        DispatchQueue.main.async { [weak self] in
            guard let self, self.previewPlayer === player else { return }
            self.previewPlayer = nil
            let handler = self.previewEndHandler
            self.previewEndHandler = nil
            handler?()
        }
    }

    static func importCustomAudioFile(from sourceURL: URL) -> NotchAlarmSound? {
        let dir = NotchAlarmSound.customSoundsDirectory
        do {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let ext = sourceURL.pathExtension.isEmpty ? "m4a" : sourceURL.pathExtension.lowercased()
            let base = sourceURL.deletingPathExtension().lastPathComponent
            let sanitizedBase = base.replacingOccurrences(of: "/", with: "-")
            let uniqueName = "\(UUID().uuidString)-\(sanitizedBase).\(ext)"
            let destURL = dir.appendingPathComponent(uniqueName)
            if FileManager.default.fileExists(atPath: destURL.path) {
                try FileManager.default.removeItem(at: destURL)
            }
            try FileManager.default.copyItem(at: sourceURL, to: destURL)
            return .custom(fileName: uniqueName, displayName: base.isEmpty ? uniqueName : base)
        } catch {
            return nil
        }
    }

    deinit {
        stopRinging()
        stopPreview()
    }
}
