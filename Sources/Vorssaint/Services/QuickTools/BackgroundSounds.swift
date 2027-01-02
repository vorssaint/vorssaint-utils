// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Combine
import Foundation

/// macOS owns playback and the sound files. Load its private hearing controls
/// only when the row is requested and omit the row if the interface changes.
final class BackgroundSounds: ObservableObject {
    struct Choice: Identifiable {
        let id: UInt
        fileprivate let name: String
        fileprivate let sound: NSObject

        func title(in language: String) -> String {
            guard #available(macOS 15.4, *),
                  sound.responds(to: NSSelectorFromString("name")),
                  let key = sound.value(forKey: "name") as? String else { return name }
            return Bundle(for: type(of: sound)).localizedString(
                forKey: "ComfortSound_\(key)", value: name, table: "HearingAidSupport",
                localizations: [Locale.Language(identifier: language)])
        }
    }

    struct State: Equatable {
        var enabled = false
        var selection: UInt?
        var volume: Double = 0
    }

    static let system: BackgroundSounds? = {
        let shared = NSSelectorFromString("sharedInstance")
        let makeSound = NSSelectorFromString("defaultComfortSoundForGroup:")
        guard let framework = Bundle(path: "/System/Library/PrivateFrameworks/HearingUtilities.framework"),
              framework.load(),
              let settingsType = NSClassFromString("HUComfortSoundsSettings") as? NSObject.Type,
              let sharedMethod = class_getClassMethod(settingsType, shared),
              let sharedTypes = method_getTypeEncoding(sharedMethod),
              String(cString: sharedTypes) == "@16@0:8",
              let settings = settingsType.perform(shared)?.takeUnretainedValue() as? NSObject,
              let soundType = NSClassFromString("HUComfortSound"),
              let factory = class_getClassMethod(soundType, makeSound),
              let types = method_getTypeEncoding(factory),
              String(cString: types) == "@24@0:8Q16" else { return nil }

        typealias MakeSound = @convention(c) (AnyClass, Selector, UInt) -> Unmanaged<AnyObject>?
        let make = unsafeBitCast(method_getImplementation(factory), to: MakeSound.self)
        // The original six sound groups gained Night and Fire in macOS 15
        // and eight more built-in sounds in macOS 26.
        let count: UInt
        if #available(macOS 26, *) { count = 16 }
        else if #available(macOS 15, *) { count = 8 }
        else { count = 6 }
        return BackgroundSounds(settings: settings, groups: 1...count) { id in
            make(soundType, makeSound, id)?.takeUnretainedValue() as? NSObject
        }
    }()

    private let settings: NSObject
    let choices: [Choice]
    @Published private(set) var state: State?

    init?(settings: NSObject, groups: ClosedRange<UInt>, sound: (UInt) -> NSObject?) {
        let required = ["comfortSoundsAvailable", "comfortSoundsEnabled", "setComfortSoundsEnabled:",
                        "selectedComfortSound", "setSelectedComfortSound:", "relativeVolume", "setRelativeVolume:"]
        guard required.allSatisfy({ settings.responds(to: NSSelectorFromString($0)) }) else { return nil }
        self.settings = settings
        choices = groups.compactMap { id in
            guard let item = sound(id), Self.group(of: item) == id,
                  item.responds(to: NSSelectorFromString("localizedName")),
                  let name = item.value(forKey: "localizedName") as? String, !name.isEmpty else { return nil }
            return Choice(id: id, name: name, sound: item)
        }
        guard !choices.isEmpty, refresh() != nil else { return nil }
    }

    private static func group(of item: NSObject?) -> UInt? {
        guard let item, item.responds(to: NSSelectorFromString("soundGroup")) else { return nil }
        return (item.value(forKey: "soundGroup") as? NSNumber)?.uintValue
    }

    var isAvailable: Bool {
        settings.value(forKey: "comfortSoundsAvailable") as? Bool == true
    }

    @discardableResult
    func refresh() -> State? {
        let current = readState()
        if state != current { state = current }
        return current
    }

    private func readState() -> State? {
        guard isAvailable,
              let enabled = settings.value(forKey: "comfortSoundsEnabled") as? Bool,
              let volume = settings.value(forKey: "relativeVolume") as? Double, volume.isFinite else { return nil }
        return State(enabled: enabled,
                     selection: Self.group(of: settings.value(forKey: "selectedComfortSound") as? NSObject),
                     volume: min(max(volume, 0), 1))
    }

    func setEnabled(_ enabled: Bool) -> Bool {
        guard let current = refresh() else { return false }
        if current.enabled == enabled { return true }
        settings.setValue(enabled, forKey: "comfortSoundsEnabled")
        return refresh()?.enabled == enabled
    }

    func play(_ id: UInt) -> Bool {
        guard let current = refresh(), let choice = choices.first(where: { $0.id == id }) else { return false }
        if current.selection != id {
            settings.setValue(choice.sound, forKey: "selectedComfortSound")
            guard refresh()?.selection == id else { return false }
        }
        return setEnabled(true)
    }

    func setVolume(_ value: Double) -> Bool {
        guard value.isFinite, isAvailable else { return false }
        let volume = min(max(value, 0), 1)
        settings.setValue(volume, forKey: "relativeVolume")
        guard let actual = refresh()?.volume else { return false }
        return abs(actual - volume) < 0.01
    }
}
