// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

enum BackgroundSoundsTests {
    @objcMembers private final class Sound: NSObject {
        let soundGroup: UInt
        let localizedName: String

        init(_ group: UInt, _ name: String) {
            soundGroup = group
            localizedName = name
        }
    }

    @objcMembers private final class Settings: NSObject {
        var comfortSoundsAvailable = true
        var comfortSoundsEnabled = false
        var relativeVolume = 0.32
        var selectedComfortSound: NSObject?
    }

    static func run(_ suite: TestSuite) {
        let settings = Settings()
        let rain = Sound(5, "Rain")
        let noise = Sound(2, "Bright Noise")
        settings.selectedComfortSound = rain
        let samples: [UInt: NSObject] = [1: NSObject(), 2: noise, 3: Sound(3, ""), 4: rain, 5: rain]
        let sounds = BackgroundSounds(settings: settings, groups: 1...6) { samples[$0] }
        suite.expect(sounds?.choices.map(\.id) == [2, 5],
                     "the menu skips missing, unnamed, invalid and mismatched system sounds")
        suite.expect(sounds?.choices.first?.title(in: "en-US") == "Bright Noise",
                     "the system name is the fallback when there is no localized sound key")
        suite.expect(sounds?.state == .init(enabled: false, selection: 5, volume: 0.32),
                     "opening the menu reads the current sound without starting playback")
        suite.expect(sounds?.play(9) == false && !settings.comfortSoundsEnabled
                     && settings.selectedComfortSound === rain,
                     "selecting an unavailable sound leaves playback untouched")
        suite.expect(sounds?.play(2) == true && settings.selectedComfortSound === noise
                     && settings.comfortSoundsEnabled && settings.relativeVolume == 0.32,
                     "selecting a sound starts playback at the user's chosen level")
        suite.expect(sounds?.setEnabled(false) == true && !settings.comfortSoundsEnabled
                     && settings.selectedComfortSound === noise,
                     "stopping preserves the selection")
        suite.expect(sounds?.setVolume(-1) == true && settings.relativeVolume == 0
                     && sounds?.setVolume(2) == true && settings.relativeVolume == 1
                     && sounds?.setVolume(.nan) == false && !settings.comfortSoundsEnabled,
                     "volume stays in range and never enables playback")
        settings.selectedComfortSound = rain
        suite.expect(sounds?.refresh()?.selection == 5 && sounds?.play(5) == true && settings.comfortSoundsEnabled,
                     "a selection made in Control Center can be resumed")
        settings.comfortSoundsAvailable = false
        suite.expect(sounds?.refresh() == nil && sounds?.setVolume(0.5) == false
                     && sounds?.setEnabled(false) == false && sounds?.play(2) == false,
                     "all controls stop writing when macOS makes sounds unavailable")
        suite.expect(BackgroundSounds(settings: NSObject(), groups: 1...1, sound: { _ in nil }) == nil,
                     "an unsupported system interface hides the row")
    }
}
