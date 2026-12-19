// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Carbon.HIToolbox
import CoreGraphics
import Foundation

/// The Spotlight (F4), dictation (F5) and Do Not Disturb (F6) keys: which presses are taken,
/// which pass through, and that a held key and its release follow what was
/// decided when it went down, whatever the modifiers do in between.
enum FunctionKeysTests {
    static func run(_ suite: TestSuite) {
        typealias Support = FunctionKeysSupport
        let f4 = Support.spotlightKeyCode
        let f5 = Support.dictationKeyCode
        let f6 = Support.doNotDisturbKeyCode
        let both = Support.Configuration(micMuteEnabled: true, sleepEnabled: true, microphoneMuteAvailable: true)
        let all = Support.Configuration(micMuteEnabled: true, sleepEnabled: true, microphoneMuteAvailable: true,
                                        findEnabled: true)
        let findOnly = Support.Configuration(micMuteEnabled: false, sleepEnabled: false,
                                             microphoneMuteAvailable: false, findEnabled: true)
        /// What a press of `key` does as it goes down.
        func decide(_ key: Int64, modifiers: Bool = false, _ configuration: Support.Configuration) -> Support.Decision {
            Support.pressDecision(keyCode: key, hasModifiers: modifiers, configuration: configuration)
        }
        enum Event {
            case down(Int64, mods: Bool = false), again(Int64, mods: Bool = false), up(Int64, mods: Bool = false)
        }
        /// What each event of a sequence does, the repeats and the release of a key following its press.
        func play(_ events: [Event], _ configuration: Support.Configuration) -> [Support.Decision] {
            var presses = Support.Presses()
            return events.map { event in
                switch event {
                case .down(let key, let mods):
                    return presses.decision(keyCode: key, isKeyDown: true, isAutoRepeat: false,
                                            hasModifiers: mods, configuration: configuration)
                case .again(let key, let mods):
                    return presses.decision(keyCode: key, isKeyDown: true, isAutoRepeat: true,
                                            hasModifiers: mods, configuration: configuration)
                case .up(let key, let mods):
                    return presses.decision(keyCode: key, isKeyDown: false, isAutoRepeat: false,
                                            hasModifiers: mods, configuration: configuration)
                }
            }
        }

        suite.expect(f4 == 177 && f5 == 176 && f6 == 178,
                     "the key codes are the ones an Apple keyboard sends for F4, F5 and F6")
        suite.expect(Support.Key(keyCode: f4) == .spotlight && Support.Key(keyCode: f5) == .dictation
                     && Support.Key(keyCode: f6) == .doNotDisturb
                     && Support.Key(keyCode: 96) == nil && Support.Key(keyCode: 0) == nil,
                     "only the Spotlight, dictation and Do Not Disturb keys are recognized")

        // F4 presses Command-F, whatever the other two are set to.
        suite.expect(decide(f4, all) == .perform(.findInFrontApp) && decide(f4, findOnly) == .perform(.findInFrontApp),
                     "F4 presses Command-F when it is switched on, with or without the microphone mute installed")
        suite.expect(decide(f4, both) == .passThrough && decide(f4, .off) == .passThrough,
                     "F4 stays Spotlight while its own switch is off")
        suite.expect(decide(f5, findOnly) == .passThrough && decide(f6, findOnly) == .passThrough,
                     "switching F4 on takes neither of the other two keys")
        suite.expect(decide(f4, all) != decide(f5, all) && decide(f4, all) != decide(f6, all)
                     && decide(f5, all) == .perform(.toggleMicrophone) && decide(f6, all) == .perform(.sleepSystem),
                     "with all three on, each key keeps its own job")
        suite.expect(play([.down(f4), .again(f4), .again(f4), .up(f4)], findOnly)
                        == [.perform(.findInFrontApp), .swallow, .swallow, .swallow],
                     "a held F4 searches once and neither the repeat nor the release reaches Spotlight")
        suite.expect(decide(f4, modifiers: true, findOnly) == .passThrough
                     && play([.down(f4, mods: true), .again(f4, mods: true), .up(f4, mods: true)], findOnly)
                        == [.passThrough, .passThrough, .passThrough],
                     "F4 held with Command, Control, Option or Shift belongs to the system from press to release")
        suite.expect(Support.findShortcutFlags == .maskCommand
                     && !Support.findShortcutFlags.contains(.maskSecondaryFn),
                     "it presses Command alone with the key, without the Fn flag F4 arrives with")
        // The key is the one that types F under Command on the keyboard in use, not key 3: on Dvorak
        // that key types U, and Command-U is some other app's action; Colemak puts F where QWERTY has E.
        let installed = TISCreateInputSourceList(nil, true).takeRetainedValue() as! [TISInputSource]
        func layoutData(_ id: String) -> Data? {
            guard let source = installed.first(where: { source in
                guard let pointer = TISGetInputSourceProperty(source, kTISPropertyInputSourceID) else { return false }
                return Unmanaged<CFString>.fromOpaque(pointer).takeUnretainedValue() as String == id
            }), let pointer = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) else { return nil }
            return Unmanaged<CFData>.fromOpaque(pointer).takeUnretainedValue() as Data
        }
        let findKeys: [(id: String, key: Int)] = [
            ("com.apple.keylayout.US", kVK_ANSI_F),
            ("com.apple.keylayout.Dvorak", kVK_ANSI_Y),
            ("com.apple.keylayout.DVORAK-QWERTYCMD", kVK_ANSI_F),
            ("com.apple.keylayout.Colemak", kVK_ANSI_E),
            ("com.apple.keylayout.Russian", kVK_ANSI_F)]
        for (id, key) in findKeys {
            guard let layout = layoutData(id) else {
                suite.expect(false, "the native \(id) keyboard table is available")
                continue
            }
            suite.expect(Support.findKeyCode(layout: layout) == CGKeyCode(key),
                         "Command-F is typed with key \(key) on \(id), got \(String(describing: Support.findKeyCode(layout: layout)))")
        }
        suite.expect(Support.findKeyCode(layout: Data()) == nil,
                     "a layout with no key that types F under Command gets none, rather than a key of some other shortcut")
        let service = (try? String(contentsOfFile: "Sources/Vorssaint/Services/FunctionKeys/FunctionKeysService.swift",
                                   encoding: .utf8)) ?? ""
        suite.expect(service.contains("FunctionKeysSupport.findKeyCode()") && !service.contains("virtualKey: 3"),
                     "the service types Command-F with the key of the layout in use, never a fixed key")
        suite.expect(service.contains("presses.decision(") && service.contains("presses.reset()"),
                     "the service decides every key event through the presses it remembers and forgets them when the tap stops")
        suite.expect(service.contains("MainHandledTap.create(") && service.contains("MainHandledTap.retire(")
                     && !service.contains("CGEvent.tapCreate(") && !service.contains("CFRunLoopGetMain()"),
                     "the keys' tap is served by its own thread and handed back through the same helper, never served by the main run loop")
        let notice = String(service.components(separatedBy: "tapDisabledByTimeout").dropFirst().first?.prefix(700) ?? "")
        suite.expect(notice.contains("presses.reset()"),
                     "a notice that the tap missed an event drops what was tracked about the keys")

        suite.expect(decide(f5, both) == .perform(.toggleMicrophone),
                     "F5 toggles the microphone mute when it is switched on")
        suite.expect(decide(f6, both) == .perform(.sleepSystem),
                     "F6 puts the Mac to sleep when it is switched on")
        suite.expect(decide(f5, .off) == .passThrough && decide(f6, .off) == .passThrough,
                     "nothing is taken while the feature is off")
        suite.expect(decide(f5, Support.Configuration(micMuteEnabled: false, sleepEnabled: true,
                                                      microphoneMuteAvailable: true)) == .passThrough
                     && decide(f6, Support.Configuration(micMuteEnabled: true, sleepEnabled: false,
                                                         microphoneMuteAvailable: true)) == .passThrough,
                     "each key follows its own switch")
        suite.expect(decide(f5, Support.Configuration(micMuteEnabled: true, sleepEnabled: true,
                                                      microphoneMuteAvailable: false)) == .passThrough
                     && decide(f6, Support.Configuration(micMuteEnabled: true, sleepEnabled: true,
                                                         microphoneMuteAvailable: false)) == .perform(.sleepSystem),
                     "F5 is left to dictation when the microphone mute is not installed, and F6 is unaffected")
        suite.expect(decide(96, both) == .passThrough && decide(0, both) == .passThrough
                     && play([.down(96), .again(96), .up(96), .up(36)], both)
                        == [.passThrough, .passThrough, .passThrough, .passThrough],
                     "every other key passes through untouched")

        suite.expect(play([.down(f5), .again(f5), .again(f5)], both) == [.perform(.toggleMicrophone), .swallow, .swallow]
                     && play([.down(f6), .again(f6)], both) == [.perform(.sleepSystem), .swallow],
                     "a held key repeats nothing and is still kept from the system")
        suite.expect(play([.down(f5), .up(f5)], both) == [.perform(.toggleMicrophone), .swallow]
                     && play([.down(f6), .up(f6)], both) == [.perform(.sleepSystem), .swallow],
                     "the release of a taken key is kept from the system too")
        suite.expect(decide(f5, modifiers: true, both) == .passThrough
                     && decide(f6, modifiers: true, both) == .passThrough
                     && play([.down(f5, mods: true), .up(f5, mods: true)], both) == [.passThrough, .passThrough],
                     "a key held with Command, Control, Option or Shift belongs to the system")

        // The repeats and the release follow the press they belong to, not the modifiers held when
        // they arrive. Command-F5 is VoiceOver: letting Command go first must not make the release
        // ours, and a press that was ours must not leak its release if Command arrives before it.
        suite.expect(play([.down(f5, mods: true), .up(f5)], both) == [.passThrough, .passThrough],
                     "a key pressed with Command and released after Command let go still sends its release to the system")
        suite.expect(play([.down(f5), .again(f5, mods: true), .up(f5, mods: true)], both)
                        == [.perform(.toggleMicrophone), .swallow, .swallow],
                     "a taken key released with Command held is still kept from the system")
        suite.expect(play([.down(f5, mods: true), .again(f5), .again(f5), .up(f5)], both)
                        == [.passThrough, .passThrough, .passThrough, .passThrough],
                     "the repeats of a key the system saw go down keep reaching it when the modifiers are let go")
        suite.expect(play([.again(f5), .up(f5)], both) == [.passThrough, .passThrough]
                     && play([.up(f6)], both) == [.passThrough],
                     "a repeat or a release with no press seen, as when the tap starts while a key is held, goes to the system")
        suite.expect(play([.down(f4), .down(f5, mods: true), .up(f4), .up(f5)], all)
                        == [.perform(.findInFrontApp), .passThrough, .swallow, .passThrough],
                     "two keys held at once each keep their own decision")
        suite.expect(play([.down(f5), .up(f5), .up(f5), .again(f5)], both)
                        == [.perform(.toggleMicrophone), .swallow, .passThrough, .passThrough],
                     "a taken press is forgotten once it is released")
        var presses = Support.Presses()
        func press(_ key: Int64, down: Bool, modifiers: Bool = false, _ configuration: Support.Configuration) -> Support.Decision {
            presses.decision(keyCode: key, isKeyDown: down, isAutoRepeat: false,
                             hasModifiers: modifiers, configuration: configuration)
        }
        _ = press(f5, down: true, both)
        suite.expect(press(f5, down: false, .off) == .swallow,
                     "switching the feature off while a taken key is held still keeps its release from the system")
        _ = press(f6, down: true, .off)
        suite.expect(press(f6, down: false, both) == .passThrough,
                     "switching the feature on while a key the system saw go down is held leaves its release to the system")
        _ = press(f5, down: true, both)
        suite.expect(press(f5, down: true, modifiers: true, both) == .passThrough
                     && press(f5, down: false, both) == .passThrough,
                     "a press that follows a release that never came is decided afresh")
        _ = press(f4, down: true, all)
        presses.reset()
        suite.expect(press(f4, down: false, all) == .passThrough,
                     "the presses are forgotten when the tap goes away")
        suite.expect(Support.shortcutModifiers == [.maskCommand, .maskControl, .maskAlternate, .maskShift]
                     && !Support.shortcutModifiers.contains(.maskSecondaryFn),
                     "the Fn modifier alone does not count as a shortcut")

        suite.expect(findOnly.wantsTap && !Support.Configuration(micMuteEnabled: false, sleepEnabled: false,
                                                                 microphoneMuteAvailable: true).wantsTap,
                     "F4 alone is enough to run the tap")
        suite.expect(!Support.Configuration.off.wantsTap && both.wantsTap
                     && Support.Configuration(micMuteEnabled: false, sleepEnabled: true,
                                              microphoneMuteAvailable: false).wantsTap
                     && !Support.Configuration(micMuteEnabled: true, sleepEnabled: false,
                                               microphoneMuteAvailable: false).wantsTap,
                     "the tap runs only when a switched-on key can actually do its job")

        // The feature's place in the catalog and its defaults.
        suite.expect(AppFeature.functionKeys.rawValue == "functionKeys",
                     "the feature keeps a stable id")
        suite.expect(Defaults.registeredDefaults[DefaultsKey.functionKeysMicMuteEnabled] as? Bool == false
                     && Defaults.registeredDefaults[DefaultsKey.functionKeysSleepEnabled] as? Bool == false
                     && Defaults.registeredDefaults[DefaultsKey.functionKeysFindEnabled] as? Bool == false,
                     "all three keys are off by default")
        suite.expect(AppFeature.functionKeys.enabledKeys
                        == [DefaultsKey.functionKeysMicMuteEnabled, DefaultsKey.functionKeysSleepEnabled,
                            DefaultsKey.functionKeysFindEnabled],
                     "the feature counts as on when any key is switched on")
        suite.expect(!AppFeature.functionKeys.installedByDefault,
                     "the feature is not installed until someone adds it")
        suite.expect(AppFeature.functionKeys.permissions == [.accessibility],
                     "the tap needs Accessibility")
    }
}
