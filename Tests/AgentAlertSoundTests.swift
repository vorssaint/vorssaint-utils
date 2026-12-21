// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

enum AgentAlertSoundTests {
    static func run(_ suite: TestSuite) {
        configuration(suite)
        storage(suite)
        localization(suite)
    }

    private static func configuration(_ suite: TestSuite) {
        let name = "com.vorssaint.tests.AgentAlertSound." + UUID().uuidString
        let defaults = UserDefaults(suiteName: name)!
        defer { defaults.removePersistentDomain(forName: name) }
        let initial = AgentAlertSoundConfiguration(event: .inputRequired, defaults: defaults)
        suite.expect(!initial.enabled && initial.preset == "Glass" && initial.volume == 0.5 && initial.customPath == nil,
                     "upgrading does not start playing sounds without opting in")
        suite.expect(!AgentAlertSoundSupport.shouldPlay(initial, featureEnabled: true, preview: false)
                     && AgentAlertSoundSupport.shouldPlay(initial, featureEnabled: false, preview: true),
                     "muted events remain silent while an explicit preview remains available")
        defaults.set(true, forKey: AgentAlertEvent.inputRequired.enabledKey)
        defaults.set(0.25, forKey: AgentAlertEvent.inputRequired.volumeKey)
        defaults.set("Tink", forKey: AgentAlertEvent.inputRequired.presetKey)
        let enabled = AgentAlertSoundConfiguration(event: .inputRequired, defaults: defaults)
        let completed = AgentAlertSoundConfiguration(event: .completed, defaults: defaults)
        suite.expect(enabled.enabled && enabled.volume == 0.25 && enabled.preset == "Tink"
                     && !completed.enabled && completed.volume == 0.5 && completed.preset == "Pop",
                     "event switches, volumes and presets remain independent")
        suite.expect(AgentAlertSoundSupport.shouldPlay(enabled, featureEnabled: true, preview: false)
                     && !AgentAlertSoundSupport.shouldPlay(enabled, featureEnabled: false, preview: false),
                     "automatic audio stops with the parent feature")
        for (raw, expected) in [(-3.0, 0.0), (7.0, 1.0), (.infinity, 0.5), (.nan, 0.5)] {
            defaults.set(raw, forKey: AgentAlertEvent.inputRequired.volumeKey)
            let config = AgentAlertSoundConfiguration(event: .inputRequired, defaults: defaults)
            suite.expect(config.volume == Float(expected), "invalid volume is bounded before playback")
        }
        defaults.set(0.0, forKey: AgentAlertEvent.inputRequired.volumeKey)
        suite.expect(!AgentAlertSoundSupport.shouldPlay(AgentAlertSoundConfiguration(event: .inputRequired, defaults: defaults),
                                                      featureEnabled: true, preview: true),
                     "zero volume also silences previews")
        defaults.set("../../Documents/private", forKey: AgentAlertEvent.inputRequired.presetKey)
        suite.expect(AgentAlertSoundConfiguration(event: .inputRequired, defaults: defaults).preset == "Glass"
                     && AgentAlertSoundSupport.systemURL("../../Documents/private") == nil,
                     "unrecognized presets cannot become arbitrary file reads")
        let portable = SettingsBackupSupport.exportKeys()
        for event in AgentAlertEvent.allCases {
            suite.expect(portable.contains(event.enabledKey) && portable.contains(event.volumeKey) && portable.contains(event.presetKey)
                         && !portable.contains(event.customPathKey),
                         "backups carry sound preferences without machine-local audio paths")
        }
    }

    private static func storage(_ suite: TestSuite) {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("agent-sound-tests-" + UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = AgentAlertSoundStore(directory: root.appendingPathComponent("sounds", isDirectory: true))
        let source = root.appendingPathComponent("Soft chime.WAV")
        let bytes = Data("test audio payload".utf8)
        do {
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
            try bytes.write(to: source)
            var validations = 0
            let first = try store.importFile(source, event: .inputRequired, previousPath: nil) {
                validations += 1
                return $0 == bytes
            }
            suite.expect(validations == 1 && (try? Data(contentsOf: first)) == bytes,
                         "an imported sound is a validated durable copy of the selected data")
            suite.expect(store.ownedURL(first.path, event: .inputRequired) == first
                         && store.ownedURL(first.path, event: .completed) == nil,
                         "an event only owns its own imported sound")
            let mode = (try? FileManager.default.attributesOfItem(atPath: first.path)[.posixPermissions]) as? NSNumber
            suite.expect(mode?.intValue == 0o600, "copied audio is readable by its owner only")
            do {
                _ = try store.importFile(source, event: .inputRequired, previousPath: first.path) { _ in false }
                suite.expect(false, "invalid audio must be rejected")
            } catch {
                suite.expect(FileManager.default.fileExists(atPath: first.path),
                             "a rejected replacement preserves the previously selected sound")
            }
            let other = try store.importFile(source, event: .completed, previousPath: nil) { _ in true }
            let replacement = try store.importFile(source, event: .inputRequired, previousPath: first.path) { _ in true }
            suite.expect(!FileManager.default.fileExists(atPath: first.path)
                         && FileManager.default.fileExists(atPath: other.path)
                         && FileManager.default.fileExists(atPath: source.path),
                         "replacing a sound deletes only the replaced copy, preserving the source and other event")
            try FileManager.default.removeItem(at: source)
            suite.expect((try? Data(contentsOf: replacement)) == bytes,
                         "deleting the original audio does not break the imported alert")
            store.remove(other.path, event: .inputRequired)
            suite.expect(FileManager.default.fileExists(atPath: other.path),
                         "a mismatched event cannot delete another event's import")
            let external = root.appendingPathComponent(replacement.lastPathComponent)
            try bytes.write(to: external)
            store.remove(external.path, event: .inputRequired)
            suite.expect(FileManager.default.fileExists(atPath: external.path),
                         "a tampered preference cannot delete an external file with a matching name")
            let symlink = store.directory.appendingPathComponent("inputRequired-" + UUID().uuidString + "-link.wav")
            try FileManager.default.createSymbolicLink(at: symlink, withDestinationURL: external)
            suite.expect(store.ownedURL(symlink.path, event: .inputRequired) == nil,
                         "an import cannot redirect playback through a symbolic link")
            store.remove(replacement.path, event: .inputRequired)
            suite.expect(!FileManager.default.fileExists(atPath: replacement.path),
                         "removing a custom sound removes its managed copy")
            let unsupported = root.appendingPathComponent("sound.txt")
            try bytes.write(to: unsupported)
            var decoderCalled = false
            do {
                _ = try store.importFile(unsupported, event: .inputRequired, previousPath: nil) { _ in decoderCalled = true; return true }
                suite.expect(false, "an unsupported file type must not import")
            } catch { suite.expect(!decoderCalled, "unsupported extensions are rejected before decoding") }
            let oversized = root.appendingPathComponent("large.wav")
            try Data(repeating: 0, count: AgentAlertSoundSupport.maximumBytes + 1).write(to: oversized)
            do {
                _ = try store.importFile(oversized, event: .inputRequired, previousPath: nil) { _ in decoderCalled = true; return true }
                suite.expect(false, "oversized audio must not import")
            } catch { suite.expect(!decoderCalled, "oversized files are rejected before decoding") }
        } catch { suite.expect(false, "sound storage fixture failed: \(error)") }
    }

    private static func localization(_ suite: TestSuite) {
        let base = FeatureStrings.agentAlertSounds(.enUS)
        for language in AppLanguage.allCases {
            LocalizationTests.check(FeatureStrings.agentAlertSounds(language), against: base,
                                    name: "agent sounds \(language.rawValue)", suite: suite)
        }
    }
}
