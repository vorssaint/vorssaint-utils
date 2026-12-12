// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

enum AgentAlertEvent: String, CaseIterable, Identifiable {
    case inputRequired, completed
    var id: String { rawValue }
    var defaultPreset: String { self == .inputRequired ? "Glass" : "Pop" }
    var enabledKey: String {
        self == .inputRequired ? DefaultsKey.notchAgentsInputSoundEnabled : DefaultsKey.notchAgentsCompletedSoundEnabled
    }
    var presetKey: String {
        self == .inputRequired ? DefaultsKey.notchAgentsInputSoundPreset : DefaultsKey.notchAgentsCompletedSoundPreset
    }
    var volumeKey: String {
        self == .inputRequired ? DefaultsKey.notchAgentsInputSoundVolume : DefaultsKey.notchAgentsCompletedSoundVolume
    }
    var customPathKey: String {
        self == .inputRequired ? DefaultsKey.notchAgentsInputSoundPath : DefaultsKey.notchAgentsCompletedSoundPath
    }
}

struct AgentAlertSoundConfiguration: Equatable {
    let enabled: Bool
    let preset: String
    let volume: Float
    let customPath: String?

    init(event: AgentAlertEvent, defaults: UserDefaults = .standard) {
        enabled = defaults.bool(forKey: event.enabledKey)
        let stored = defaults.string(forKey: event.presetKey) ?? event.defaultPreset
        preset = AgentAlertSoundSupport.presets.contains(stored) || stored == AgentAlertSoundSupport.customPreset
            ? stored : event.defaultPreset
        let level = defaults.object(forKey: event.volumeKey) as? Double ?? 0.5
        volume = Float(level.isFinite ? min(1, max(0, level)) : 0.5)
        customPath = defaults.string(forKey: event.customPathKey).flatMap { $0.isEmpty ? nil : $0 }
    }
}

enum AgentAlertSoundSupport {
    static let presets = ["Glass", "Tink", "Pop", "Purr", "Ping", "Submarine"]
    static let customPreset = "custom"
    static let supportedExtensions: Set<String> = ["wav", "mp3", "aiff", "aif", "m4a"]
    static let maximumBytes = 10 * 1024 * 1024
    static let maximumDuration: TimeInterval = 30

    static func systemURL(_ preset: String) -> URL? {
        guard presets.contains(preset) else { return nil }
        return URL(fileURLWithPath: "/System/Library/Sounds/\(preset).aiff")
    }

    /// The preview is deliberate user input. Automatic sounds also require
    /// the island's agent feature and this event's own sound switch.
    static func shouldPlay(_ config: AgentAlertSoundConfiguration, featureEnabled: Bool, preview: Bool) -> Bool {
        config.volume > 0 && (preview || (featureEnabled && config.enabled))
    }
}

/// A file selected by the user is copied, so moving the original does not
/// break alerts. Preference paths never authorize reading or deleting files
/// outside this store; restored settings cannot name arbitrary local files.
struct AgentAlertSoundStore {
    enum Failure: Error { case invalidAudio, unavailable }
    let directory: URL

    func ownedURL(_ path: String?, event: AgentAlertEvent) -> URL? {
        guard let path else { return nil }
        let url = URL(fileURLWithPath: path).standardizedFileURL
        let name = url.lastPathComponent
        let suffix = name.dropFirst(event.rawValue.count + 1)
        guard url.deletingLastPathComponent() == directory.standardizedFileURL,
              name.hasPrefix(event.rawValue + "-"), suffix.count > 37,
              UUID(uuidString: String(suffix.prefix(36))) != nil,
              suffix.dropFirst(36).first == "-",
              AgentAlertSoundSupport.supportedExtensions.contains(url.pathExtension.lowercased()),
              let info = try? url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey]),
              info.isRegularFile == true, info.isSymbolicLink != true else { return nil }
        return url
    }

    func importFile(_ source: URL, event: AgentAlertEvent, previousPath: String?,
                    validate: (Data) -> Bool) throws -> URL {
        guard source.isFileURL,
              AgentAlertSoundSupport.supportedExtensions.contains(source.pathExtension.lowercased()),
              let info = try? source.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]),
              info.isRegularFile == true, let size = info.fileSize,
              size > 0, size <= AgentAlertSoundSupport.maximumBytes,
              let data = boundedData(source), !data.isEmpty,
              data.count <= AgentAlertSoundSupport.maximumBytes, validate(data)
        else { throw Failure.invalidAudio }
        guard PrivateFileStore.createDirectory(at: directory) else { throw Failure.unavailable }
        let destination = directory.appendingPathComponent(event.rawValue + "-" + UUID().uuidString + "-" + source.lastPathComponent)
        guard PrivateFileStore.write(data, to: destination) else { throw Failure.unavailable }
        // Only after a valid replacement has been durably saved can the old
        // import go. The selected source and the other event's sound survive.
        if let previous = ownedURL(previousPath, event: event), previous != destination {
            try? FileManager.default.removeItem(at: previous)
        }
        return destination
    }

    func remove(_ path: String?, event: AgentAlertEvent) {
        if let url = ownedURL(path, event: event) { try? FileManager.default.removeItem(at: url) }
    }

    private func boundedData(_ url: URL) -> Data? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        // Bound the read itself, even if the selected file grows after its
        // metadata was checked.
        return try? handle.read(upToCount: AgentAlertSoundSupport.maximumBytes + 1)
    }
}
