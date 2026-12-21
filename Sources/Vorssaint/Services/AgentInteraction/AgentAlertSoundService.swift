// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AVFoundation
import Foundation

/// One short alert at a time, independent of macOS notification volume.
/// Called on the main thread with the rest of the island's presentation.
final class AgentAlertSoundService {
    static let shared = AgentAlertSoundService()
    private var player: AVAudioPlayer?
    private var playingEvent: AgentAlertEvent?
    private var isPreview = false
    private var preferenceObserver: NSObjectProtocol?

    private init() {
        preferenceObserver = NotificationCenter.default.addObserver(
            forName: UserDefaults.didChangeNotification, object: UserDefaults.standard, queue: .main
        ) { [weak self] _ in self?.syncWithPreferences() }
    }

    private var store: AgentAlertSoundStore? {
        PrivateFileStore.containerURL.map { AgentAlertSoundStore(directory: $0.appendingPathComponent("AgentAlertSounds", isDirectory: true)) }
    }

    @discardableResult
    func play(_ event: AgentAlertEvent, preview: Bool = false) -> Bool {
        let config = AgentAlertSoundConfiguration(event: event)
        guard AgentAlertSoundSupport.shouldPlay(config, featureEnabled: NotchAgentSupport.isEnabled(), preview: preview)
        else { return false }
        stop()
        let imported = config.preset == AgentAlertSoundSupport.customPreset
            ? store?.ownedURL(config.customPath, event: event) : nil
        let fallback = AgentAlertSoundSupport.systemURL(
            config.preset == AgentAlertSoundSupport.customPreset ? event.defaultPreset : config.preset)
        guard let url = imported ?? fallback,
              let audio = try? AVAudioPlayer(contentsOf: url), audio.duration > 0,
              audio.duration.isFinite, audio.duration <= AgentAlertSoundSupport.maximumDuration else { return false }
        audio.volume = config.volume
        audio.numberOfLoops = 0
        player = audio
        playingEvent = event
        isPreview = preview
        return audio.play()
    }

    func stopPreview() {
        if isPreview { stop() }
    }

    func stop() {
        player?.stop()
        player = nil
        playingEvent = nil
        isPreview = false
    }

    func syncWithPreferences() {
        guard let event = playingEvent else { return }
        let config = AgentAlertSoundConfiguration(event: event)
        guard AgentAlertSoundSupport.shouldPlay(config, featureEnabled: NotchAgentSupport.isEnabled(), preview: isPreview)
        else { stop(); return }
        player?.volume = config.volume
    }

    func importFile(_ url: URL, event: AgentAlertEvent) throws {
        guard let store else { throw AgentAlertSoundStore.Failure.unavailable }
        let defaults = UserDefaults.standard
        let imported = try store.importFile(url, event: event, previousPath: defaults.string(forKey: event.customPathKey)) { data in
            guard let player = try? AVAudioPlayer(data: data) else { return false }
            return player.duration.isFinite && player.duration > 0
                && player.duration <= AgentAlertSoundSupport.maximumDuration
        }
        stop()
        defaults.set(imported.path, forKey: event.customPathKey)
        defaults.set(AgentAlertSoundSupport.customPreset, forKey: event.presetKey)
    }

    func removeImport(_ event: AgentAlertEvent) {
        stop()
        let defaults = UserDefaults.standard
        store?.remove(defaults.string(forKey: event.customPathKey), event: event)
        defaults.removeObject(forKey: event.customPathKey)
        defaults.set(event.defaultPreset, forKey: event.presetKey)
    }

    func importedName(_ event: AgentAlertEvent) -> String? {
        guard let url = store?.ownedURL(UserDefaults.standard.string(forKey: event.customPathKey), event: event) else { return nil }
        // Keep the selected file's name while hiding the store's UUID prefix.
        return String(url.lastPathComponent.dropFirst(event.rawValue.count + 38))
    }

    deinit {
        if let preferenceObserver { NotificationCenter.default.removeObserver(preferenceObserver) }
        player?.stop()
    }
}
