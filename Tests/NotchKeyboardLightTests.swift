// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

enum NotchKeyboardLightTests {
    static func run(_ suite: TestSuite) {
        for code in 0...31 {
            for state in [0, 10, 11, 255] {
                for repeatBit in [0, 1] {
                    let payload = (code << 16) | (state << 8) | repeatBit
                    let key = BrightnessSupport.keyboardLightKey(subtype: 8, data1: payload)
                    suite.expect((key != nil) == ((21...23).contains(code) && (state == 10 || state == 11))
                                 && key?.isKeyDown != (state == 11) && (key == nil || key?.isRepeat == (repeatBit == 1)),
                           "only native illumination presses and releases, repeats included, are keyboard light keys")
                    suite.expect(BrightnessSupport.keyboardLightKey(subtype: 1, data1: payload) == nil,
                           "other system event types never become keyboard light keys")
                }
            }
        }
        let up = BrightnessSupport.keyboardLightKey(subtype: 8, data1: (21 << 16) | (10 << 8))
        let down = BrightnessSupport.keyboardLightKey(subtype: 8, data1: (22 << 16) | (10 << 8))
        let toggle = BrightnessSupport.keyboardLightKey(subtype: 8, data1: (23 << 16) | (10 << 8))
        suite.expect(up?.action == .up && down?.action == .down && toggle?.action == .toggle,
                     "the illumination codes read as up, down and on/off")
        let step = BrightnessSupport.keyboardLightStep
        func after(_ action: BrightnessSupport.KeyboardLightKey.Action, _ current: Float, last: Float? = nil) -> Float {
            BrightnessSupport.keyboardLightLevel(after: action, current: current, lastNonzero: last)
        }
        suite.expect(after(.up, 0.5) == 0.5 + step && after(.down, 0.5) == 0.5 - step,
                     "a key moves the light one system step")
        suite.expect(after(.up, 1) == 1 && after(.down, 0) == 0, "a step stays within the light's range")
        suite.expect(after(.toggle, 0.75) == 0 && after(.toggle, 0, last: 0.75) == 0.75
                     && after(.toggle, 0) == BrightnessSupport.defaultKeyboardLightLevel,
                     "the on/off key brings back the last level, or the default one")
        func ignored(_ start: Float, _ target: Float, _ level: Float, failed: Bool = false) -> Bool {
            BrightnessSupport.keyboardLightKeysFail(from: start, to: target, level: level, failed: failed)
        }
        suite.expect(ignored(0.5, 0.5 + step, 0.5) && ignored(0.75, 0, 0.75),
                     "a light that stays put after an accepted write hands the keys back to the system")
        suite.expect(!ignored(0.5, 0.5 + step, 0.5 + step) && !ignored(0.5, 0.5 + step, 0.51),
                     "a light that reached its level, or is still fading to it, keeps its keys")
        suite.expect(!ignored(1, 1, 1) && !ignored(0, 0, 0) && !ignored(0.5, 0.5, 0.5),
                     "a step at the end of the range, or keys that cancel out, are no failure")
        suite.expect(ignored(0.5, 0.75, 0.5, failed: true) && ignored(0.5, 0.5, 0.5, failed: true)
                     && !ignored(0.5, 0.75, 0.6, failed: true),
                     "after a failure only a write that moves the light brings the keys back to the island")
        typealias Key = BrightnessSupport.KeyboardLightKey
        var owner = BrightnessSupport.KeyboardLightKeyOwnership()
        var asked = 0
        func press(_ key: Key, app: Bool) -> Bool { owner.answers(key) { asked += 1; return app } }
        suite.expect(press(Key(action: .up, isKeyDown: true), app: true)
                     && press(Key(action: .up, isKeyDown: true, isRepeat: true), app: false)
                     && press(Key(action: .up, isKeyDown: false), app: false) && asked == 1,
                     "a key the app took at its first press keeps its repeats and release")
        asked = 0
        suite.expect(!press(Key(action: .down, isKeyDown: true), app: false)
                     && !press(Key(action: .down, isKeyDown: true, isRepeat: true), app: true)
                     && !press(Key(action: .down, isKeyDown: false), app: true) && asked == 1,
                     "a key left to the system stays there through its repeats and release")
        suite.expect(!press(Key(action: .toggle, isKeyDown: false), app: true),
                     "a release without a press the app took goes on to the system")
        func answers(routes: Bool = true, shows: Bool = true, plain: Bool = true) -> Bool {
            BrightnessSupport.islandAnswersKeyboardLightKey(islandRoutes: routes, islandShowsNotices: shows, plain: plain)
        }
        suite.expect(answers(), "a plain press is answered by the island in place of the system's overlay")
        suite.expect(!answers(routes: false) && !answers(shows: false),
                     "without the island's keyboard light notice the system keeps its own overlay")
        suite.expect(!answers(plain: false), "a modified press, as Option-Shift's finer steps, stays with the system")
        let domain = "com.vorssaint.tests.notch-keyboard-light"
        let defaults = UserDefaults(suiteName: domain)!
        defaults.removePersistentDomain(forName: domain)
        defer { defaults.removePersistentDomain(forName: domain) }
        for (key, value) in Defaults.registeredDefaults where key.hasPrefix("notch") { defaults.set(value, forKey: key) }
        for (key, value) in AppFeature.availabilityDefaults { defaults.set(value, forKey: key) }
        defaults.set(true, forKey: DefaultsKey.notchEnabled)
        defaults.set(false, forKey: DefaultsKey.brightnessControlEnabled)
        suite.expect(NotchSupport.routes(.keyboardLight, in: defaults), "installed keyboard light notices start enabled")
        defaults.set(false, forKey: DefaultsKey.notchKeyboardLight)
        suite.expect(!NotchSupport.routes(.keyboardLight, in: defaults), "keyboard light notices can be turned off")
        defaults.set(true, forKey: DefaultsKey.notchKeyboardLight)
        suite.expect(NotchSupport.routes(.keyboardLight, in: defaults),
               "keyboard light does not depend on enabling display control")
        defaults.set(false, forKey: AppFeature.brightness.availabilityKey)
        suite.expect(!NotchSupport.routes(.keyboardLight, in: defaults), "removing brightness also gates its keyboard light notices")
        defaults.set(true, forKey: AppFeature.brightness.availabilityKey)
        defaults.set(false, forKey: DefaultsKey.notchEnabled)
        suite.expect(!NotchSupport.routes(.keyboardLight, in: defaults), "the notch master switch suppresses keyboard light notices")
        suite.expect(SettingsBackupSupport.exportKeys().contains(DefaultsKey.notchKeyboardLight),
               "keyboard light notice preference travels in backup")
    }
}
